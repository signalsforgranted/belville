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
import NTSClient
import NTSCrypto
import Sync

/// Handle resoling upstream server host names, sending of requests, and computating time.
///
/// Like other processors, no direct network interactions happen here to separate actions on the
/// wire with logic.
public struct NTPClientProcessor: Sendable {

    let options: NTPClientOptions

    /// NTP version 5 introduces a padding extension type - this is done to make request packet
    /// sizes at least match response sizes, which acts as a mitigation towards certain types of
    /// DDoS attacks.
    public let defaultPadding: Int = 160

    /// The specific draft version of NTP version 5 we support
    // TODO: Conform to draft -09
    public let supportedV5Draft: String = "draft-ietf-ntp-ntpv5-09"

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
            rootDelay: res.data.rootDelay.toNTPDuration(),
            rootDispersion: res.data.rootDispersion.toNTPDuration(),
            leap: res.data.leapIndicator,
            synchronised: res.data.flags.contains(.synchronized),
            precision: res.data.precision
        )
    }

    /// Construct an version 5 request.
    ///
    /// - Parameter clientCookie: A random value for the client cookie
    /// - Returns: An unauthenticated NTPv5 request packet.
    public func buildV5Request(clientCookie: UInt64) -> NTPv5Packet {
        var request = NTPv5Packet.default
        request.extensions = setupV5Extensions()
        request.clientCookie = clientCookie
        return request
    }

    /// Construct an NTS protected NTPv5 request
    ///
    /// - Parameters:
    ///   - clientCookie: A random value for the NTP client cookie
    ///   - material: NTS cookie, placeholder count and NTS keys for this request
    /// - Throws: If the NTS authenticator cannot be sealed
    /// - Returns: Request and unique identifier
    public func buildNTSV5Request(
        clientCookie: UInt64,
        material: NTSRequestMaterial
    ) throws -> (packet: NTPv5Packet, uniqueIdentifier: [UInt8]) {
        var rng = RNG()
        // Generate at least 32 bytes randomly
        let uniqueIdentifier = (0..<32).map { _ in UInt8.random(in: UInt8.min...UInt8.max, using: &rng) }
        var request = NTPv5Packet.default
        request.clientCookie = clientCookie
        request.extensions =
            [
                .uniqueIdentifier(uniqueIdentifier),
                .ntsCookie(material.cookie),
            ] + (0..<material.placeholders).map { _ in .ntsCookiePlaceholder(material.cookie.count) }
            + [
                // TODO: During interop testing, check if there are any other required extensions/values
                .serverInformation(NTPv5ServerInformation(rawValue: 0)),
                .draftIdentification(self.supportedV5Draft),
            ]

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

    /// Open and verify an NTS protected NTPv5 response.
    ///
    /// - Parameters:
    ///   - response: The parsed NTP response
    ///   - material: NTS material used in the request
    ///   - uniqueIdentifier: Identifier sent with the request
    /// - Returns: NTPv5 packet with protected fields and cookies on success, `nil` when decryption
    ///            or authentication failed.
    public func openNTSV5Response(
        _ response: NTPResultPacket<NTPv5Packet>,
        material: NTSRequestMaterial,
        uniqueIdentifier: [UInt8]
    ) -> (packet: NTPv5Packet, cookies: [[UInt8]])? {
        guard let extensions = response.packet.extensions,
            extensions.contains(where: {
                guard case .uniqueIdentifier(let returned) = $0 else { return false }
                return returned == uniqueIdentifier
            })
        else { return nil }
        guard
            let decryptedNTSPayload = NTSExtensions.openAuthenticator(
                in: response.packet,
                associatedData: response.associatedData,
                key: material.session.serverToClientKey
            )
        else { return nil }

        var packet = response.packet
        packet.protectedExtensions = decryptedNTSPayload
        let cookies = decryptedNTSPayload.compactMap { ext -> [UInt8]? in
            guard case .ntsCookie(let cookie) = ext else { return nil }
            return cookie
        }

        // TODO: remove unauthenticated extensions - these must be discarded per specification
        return (packet, cookies)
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
