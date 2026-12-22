//────────────────────────────────────────────────────────────────────────────────────────────────//
//  ┌────────────────┐
//  │   11  12  1    │  This source file is part of the Belville Project.
//  │  10    |    2  │  Copyright 2025- the Belville authors.
//  │  9     @ -- 3  │
//  │   8        4   │  Licensed under Apache License v2.0.
//  │    7  6  5     │
//  └────────────────┘
// SPDX-License-Identifier: Apache-2.0
//────────────────────────────────────────────────────────────────────────────────────────────────//

import Clock
import NIOCore
import NTP
import NTS
import NTSClient
import NTSCrypto
import Sync

/// Handle resolving upstream server host names, sending of requests, and computing time.
///
/// Like other processors, no direct network interactions happen here to separate actions on the
/// wire with logic.
public struct NTPClientProcessor: Sendable {

    let options: NTPClientOptions

    /// NTP version 5 introduces a padding extension type - this is done to make request packet
    /// sizes at least match response sizes, which acts as a mitigation against certain types of
    /// DDoS attacks.
    public let defaultPadding: Int = 160

    /// The specific draft version of NTP version 5 we support
    public let supportedV5Draft: String = NTSNPN.v5DraftIdentity

    public init(_ options: NTPClientOptions) {
        self.options = options
    }
}

extension NTPClientProcessor {

    /// Collect all values needed for internal measurement
    /// - Parameter res: Response from an NTP server
    /// - Returns: The measurement values for the Kalman filter
    func internalMeasurement(_ res: NTPClientResponse) -> InternalMeasurement<NTPDuration> {
        TwoWayMeasurement.compute(
            origin: Timestamp64.fromTimeSpecToTimestamp64(res.txTimestamp),
            receive: res.data.receiveTimestamp,
            transmit: res.data.transmitTimestamp,
            destination: Timestamp64.fromTimeSpecToTimestamp64((res.rxTimestamp)),
            roundTripDelay: res.roundTripDelay,
            rootDelay: res.data.rootDelay,
            rootDispersion: res.data.rootDispersion,
            leap: res.data.leapIndicator,
            synchronised: res.data.isSynchronised,
            precision: res.data.precision,
            stratum: res.data.stratum
        )
    }

    /// Construct a version 4 request, with optional upgrade to NTPv5 draft.
    ///
    /// Like chronyd, we carry the client cookie in the transmit timestamp so that we can later
    /// verify a given response is from our original request. This is safe because we don't use the
    /// value in calculating measurement.
    ///
    /// - Parameters:
    ///   - clientCookie: A random value for the client cookie
    ///   - upgrade: Whether or not to use the upgrade signal to NTPv5
    /// - Returns: An unauthenticated NTPv4 request packet.
    static func buildV4Request(clientCookie: UInt64, upgrade: Bool) -> NTPPacket {
        var request = NTPPacket.v4Request
        request.version = .v4(
            NTPPacket.NTPv4Fields(
                mode: .request,
                rootDelay: ShortTime(0),
                rootDispersion: ShortTime(0),
                referenceId: 0,
                referenceTimestamp: upgrade ? NTPPacket.NTPv4Fields.v5DraftUpgrade : .zero,
                originTimestamp: .zero
            )
        )
        // TODO: This should be a configuration option
        request.transmitTimestamp = Timestamp64(clientCookie)
        return request
    }

    /// Construct an version 5 request.
    ///
    /// - Parameter clientCookie: A random value for the client cookie
    /// - Returns: An unauthenticated NTPv5 request packet.
    public func buildV5Request(clientCookie: UInt64) -> NTPPacket {
        var request = NTPPacket.v5Request(clientCookie: clientCookie)
        request.extensions = setupV5Extensions()
        return request
    }

    /// Construct an NTS protected NTP request
    ///
    /// - Parameters:
    ///   - clientCookie: A random value for the NTP client cookie
    ///   - material: NTS cookie, placeholder count and NTS keys for this request
    /// - Throws: If the NTS authenticator cannot be sealed
    /// - Returns: Request and unique identifier
    public func buildNTSRequest(
        clientCookie: UInt64,
        material: NTSRequestMaterial
    ) throws -> (packet: NTPPacket, uniqueIdentifier: [UInt8]) {
        var rng = RNG()
        // Generate at least 32 bytes randomly
        let uniqueIdentifier = (0..<32).map { _ in UInt8.random(in: UInt8.min...UInt8.max, using: &rng) }
        var request: NTPPacket
        let versionExtensions: [NTPExtension]
        switch material.session.parameters.selectedProtocol {
        case .NTPv4:
            // NTS decides the version, so there is no upgrade probe
            request = Self.buildV4Request(clientCookie: clientCookie, upgrade: false)
            versionExtensions = []
        case .NTPv5Draft:
            request = NTPPacket.v5Request(clientCookie: clientCookie)
            versionExtensions = [
                .serverInformation(NTPv5ServerInformation(rawValue: 0)),
                .draftIdentification(self.supportedV5Draft),
            ]
        }
        request.extensions =
            [.uniqueIdentifier(uniqueIdentifier), .ntsCookie(material.cookie)]
            + (0..<material.placeholders).map { _ in .ntsCookiePlaceholder(material.cookie.count) }
            + versionExtensions

        // TODO: Rethink this pattern Instead of this "make temp buffer, read/write, return
        // upstream, write to new buffer" it is probably a better idea to be given one buffer and
        // just write once, reading as needed.
        var tmpBuffer = ByteBufferAllocator().buffer(capacity: 1024)
        try NTPEncoder.writePacket(request, to: &tmpBuffer)
        let associatedData = tmpBuffer.readBytes(length: tmpBuffer.readableBytes) ?? []
        request.extensions?.append(
            try NTSExtensions.sealAuthenticator(
                plaintextExtensions: [],
                associatedData: associatedData,
                key: material.session.clientToServerKey
            )
        )

        return (request, uniqueIdentifier)
    }

    /// Open and verify an NTS protected NTP response.
    ///
    /// - Parameters:
    ///   - response: The parsed NTP response
    ///   - material: NTS material used in the request
    ///   - uniqueIdentifier: Identifier sent with the request
    /// - Returns: NTP packet with protected fields and cookies on success, `nil` when decryption
    ///            or authentication failed.
    public func openNTSResponse(
        _ response: NTPResultPacket,
        material: NTSRequestMaterial,
        uniqueIdentifier: [UInt8]
    ) -> (packet: NTPPacket, cookies: [[UInt8]])? {
        guard let extensions = response.packet.extensions,
            extensions.contains(where: {
                guard case .uniqueIdentifier(let returned) = $0 else { return false }
                return returned == uniqueIdentifier
            })
        else { return nil }
        guard
            let decryptedNTSPayload = NTSExtensions.openAuthenticator(
                extensions: extensions,
                associatedData: response.associatedData,
                key: material.session.serverToClientKey
            )
        else { return nil }

        let cookies = decryptedNTSPayload.compactMap { ext -> [UInt8]? in
            guard case .ntsCookie(let cookie) = ext else { return nil }
            return cookie
        }

        // TODO: remove unauthenticated extensions - these must be discarded per specification
        return (response.packet, cookies)
    }

    /// For clients most of values we declare in extensions are fixed values, usually 0.
    /// So to save recomputation on every single request, pre-define them.
    ///
    /// - Returns: a list with extensions
    private func setupV5Extensions() -> [NTPExtension] {
        // TODO: ensure what we support here is in-line with latest draft and interop (#4)
        [
            NTPExtension.padding(self.defaultPadding),
            NTPExtension.serverInformation(NTPv5ServerInformation(rawValue: 0)),
            NTPExtension.draftIdentification(self.supportedV5Draft),
        ]
    }
}
