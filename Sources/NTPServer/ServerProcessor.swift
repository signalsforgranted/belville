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
        self.draftVersionExt = "draft-ietf-ntp-ntpv5-09"
        self.bloomFilter = bloomFilter
    }
}

extension NTPServerProcessor {

    /// Process an incoming NTP packet based on the set configuration
    /// - Parameters:
    ///   - req: The incoming NTP packet
    /// - Returns: An `NTPv5Packet` on success, or `nil` if a check failed
    // TODO: Telemetry on failure types here?
    public func handleRequest(_ req: NTPv5Packet) async -> NTPv5Packet? {

        // TODO: Switch to receive timestamps (see below for tx timestamps, same problem)
        var rxTimestamp = Clock.TimeSpec()
        guard Clock.sys_clock_gettime(Clock.realtime, &rxTimestamp) == 0 else { return nil }

        // First match the version
        if req.version != self.config.supportedVersion { return nil }
        // Drop anything that is not a request
        if req.mode != .request { return nil }
        // Then timescale
        if req.timescale != self.config.supportedTimescale { return nil }

        // Build up the basic components of the response
        var res = NTPv5Packet.default
        res.clientCookie = req.clientCookie
        res.mode = .response
        res.stratum = config.stratum
        res.poll = config.pollingInterval
        res.precision = self.precision
        res.extensions = handleExtensions(req.extensions ?? [])

        // In an ideal world, we would not be setting the transmission timestamp at this point,
        // but instead set the value as late as possible just before packet transmission.
        // This may impact potential accuracy,
        // TODO: Switch to using timestamping upstream (requires changes to swift-nio)
        var txTimestamp = Clock.TimeSpec()
        guard Clock.sys_clock_gettime(Clock.realtime, &txTimestamp) == 0 else { return nil }

        res.receiveTimestamp = Timestamp64.fromTimeSpecToTimestamp64(rxTimestamp)
        res.transmitTimestamp = Timestamp64.fromTimeSpecToTimestamp64(txTimestamp)

        if let upstreamSource {
            res.rootDelay = await upstreamSource.rootDelay.toTime32()
            let dispersion = await upstreamSource.rootDispersion(at: res.receiveTimestamp)
            res.rootDispersion = dispersion.toTime32()
            res.leapIndicator = await upstreamSource.leapIndicator
            if dispersion <= config.maximumDispersion { res.flags.insert(.synchronized) }
        } else if config.localStratum {
            res.rootDelay = NTPDuration.zero.toTime32()
            res.rootDispersion = config.localStratumDispersion.toTime32()
            res.leapIndicator = .unknown
            if config.localStratumDispersion <= config.maximumDispersion {
                res.flags.insert(.synchronized)
            }
        } else {
            res.leapIndicator = .unknown
        }
        // TODO: work out what this means for non-UTC timescales
        return res
    }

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
