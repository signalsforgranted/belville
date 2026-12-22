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
import NTP
import NTS

/// Do all the protocol logic in handling a request
///
/// This behaviour is set by a combination of protocol specification and of configuration.
public struct NTPServerProcessor: Sendable {
    let config: NTPServerConfiguration
    let serverInformationExt: NTPv5ServerInformation
    let precision: Int8
    let draftVersionExt: String
    let upstreamSource: (any UpstreamSyncSource)?
    let bloomFilter: BloomFilter

    public init(
        config: NTPServerConfiguration,
        upstreamSource: (any UpstreamSyncSource)? = nil,
        precision: Int8 = NTPDuration(seconds: Clock.systemResolution).toPrecision(),
        bloomFilter: BloomFilter
    ) {
        self.config = config
        self.upstreamSource = upstreamSource
        self.precision = precision
        // Extension values
        // TODO: set these based on configuration
        self.serverInformationExt = .ntpV5
        self.draftVersionExt = NTSNPN.v5DraftIdentity
        self.bloomFilter = bloomFilter
    }
}

extension NTPServerProcessor {

    /// Reference ID sent while serving as a local stratum
    static let localReferenceId: UInt32 = ReferenceId.encode("LOCL")!

    /// Process an incoming NTP packet based on the set configuration
    /// - Parameters:
    ///   - req: The incoming NTP packet
    /// - Returns: An `NTPPacket` on success, or `nil` if a check failed
    // TODO: Telemetry on failure types here?
    public func handleRequest(_ req: NTPPacket) async -> NTPPacket? {

        // TODO: Switch to receive timestamps (see below for tx timestamps, same problem)
        var rxTimestamp = Clock.TimeSpec()
        guard Clock.sys_clock_gettime(Clock.realtime, &rxTimestamp) == 0 else { return nil }
        let receiveTimestamp = Timestamp64.fromTimeSpecToTimestamp64(rxTimestamp)

        // Drop anything that is not a request
        guard req.isRequest, config.enabledVersions.contains(req.version.wireValue) else { return nil }

        if case .v5(let request) = req.version, request.timescale != config.timescale { return nil }
        if case .v4 = req.version, config.timescale != .UTC { return nil }

        let sync = await Self.synchronisation(config: config, upstream: upstreamSource, at: receiveTimestamp)

        // TODO: Switch to using timestamping upstream (requires changes to swift-nio)
        // TODO: work out what this means for non-UTC timescales
        var txTimestamp = Clock.TimeSpec()
        guard Clock.sys_clock_gettime(Clock.realtime, &txTimestamp) == 0 else { return nil }

        switch req.version {
        case .v4(let request):
            let uniqueIdentifier = req.extensions?.first {
                if case .uniqueIdentifier = $0 { true } else { false }
            }
            let v4leap: LeapIndicator =
                if !sync.synchronised {
                    .unknown
                } else if sync.leapIndicator == .unknown {
                    .normal
                } else {
                    sync.leapIndicator
                }
            let upgrade = NTPPacket.NTPv4Fields.v5DraftUpgrade
            let referenceTimestamp: Timestamp64 =
                if request.referenceTimestamp == upgrade, config.enabledVersions.contains(5) { upgrade } else {
                    sync.referenceTimestamp
                }
            return NTPPacket(
                leapIndicator: v4leap,
                version: .v4(
                    NTPPacket.NTPv4Fields(
                        mode: .response,
                        rootDelay: sync.rootDelay.toShortTime(),
                        rootDispersion: sync.rootDispersion.toShortTime(),
                        referenceId: sync.referenceId,
                        referenceTimestamp: referenceTimestamp,
                        originTimestamp: req.transmitTimestamp
                    )
                ),
                stratum: sync.stratum,
                poll: max(req.poll, config.pollingInterval),
                precision: self.precision,
                receiveTimestamp: receiveTimestamp,
                transmitTimestamp: Timestamp64.fromTimeSpecToTimestamp64(txTimestamp),
                extensions: uniqueIdentifier.map { [$0] }
            )
        case .v5(let request):
            return NTPPacket(
                leapIndicator: sync.leapIndicator,
                version: .v5(
                    NTPPacket.NTPv5Fields(
                        mode: .response,
                        rootDelay: sync.rootDelay.toTime32(),
                        rootDispersion: sync.rootDispersion.toTime32(),
                        timescale: .UTC,
                        era: 0,  // FIXME: hard-coded era needs fixing before 2036-02-07
                        flags: sync.synchronised ? [.synchronized] : [],
                        serverCookie: 0,
                        clientCookie: request.clientCookie
                    )
                ),
                stratum: sync.stratum,
                poll: config.pollingInterval,
                precision: self.precision,
                receiveTimestamp: receiveTimestamp,
                transmitTimestamp: Timestamp64.fromTimeSpecToTimestamp64(txTimestamp),
                extensions: handleExtensions(req.extensions ?? [])
            )
        }

    }

    /// Values shared by all responses, taken either from the upstream (if there is one), otherwise
    /// from the local stratum if it's configured, failing that we return an unsynchronised value.
    static func synchronisation(
        config: NTPServerConfiguration,
        upstream: (any UpstreamSyncSource)?,
        at time: Timestamp64
    ) async -> (
        rootDelay: NTPDuration,
        rootDispersion: NTPDuration,
        leapIndicator: LeapIndicator,
        synchronised: Bool,
        referenceTimestamp: Timestamp64,
        stratum: UInt8,
        referenceId: UInt32
    ) {
        if let upstream {
            let snapshot = await upstream.snapshot(at: time)
            let stratum: UInt8 = if let s = snapshot.stratum, (1...15).contains(s) { s } else { 0 }
            return (
                snapshot.rootDelay,
                snapshot.rootDispersion,
                snapshot.leapIndicator,
                (1...15).contains(stratum) && snapshot.rootDispersion <= config.maximumDispersion,
                snapshot.referenceTimestamp,
                stratum,
                snapshot.referenceId ?? 0
            )
        }

        if config.localStratum {
            return (
                .zero,
                config.localStratumDispersion,
                .unknown,
                (1...15).contains(config.stratum) && config.localStratumDispersion <= config.maximumDispersion,
                time,
                config.stratum,
                localReferenceId
            )
        }
        return (.zero, .zero, .unknown, false, .zero, 0, 0)
    }

    /// Handle each of the supported extensions
    private func handleExtensions(_ extensions: [NTPExtension]) -> [NTPExtension]? {
        var resExt: [NTPExtension] = []
        for ext in extensions {
            switch ext {
            case .padding(_):
                continue
            case .serverInformation(_):
                resExt.append(NTPExtension.serverInformation(self.serverInformationExt))
            case .draftIdentification(let draftVersion):
                if draftVersion == self.draftVersionExt {
                    resExt.append(NTPExtension.draftIdentification(self.draftVersionExt))
                }
            case .uniqueIdentifier(let identifier):
                resExt.append(.uniqueIdentifier(identifier))
            case .referenceIdRequest(let offset, let length):
                if let chunk = self.bloomFilter.chunk(offset: Int(offset), length: length) {
                    resExt.append(.referenceIdResponse(chunk))
                }
            default:
                continue
            }
        }
        return resExt
    }
}
