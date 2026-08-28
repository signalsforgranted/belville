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

import Configuration
import NTP
import Testing

@testable import NTPServer

struct NTPServerProcessorTests {
    func boilerPlateConfiguration() throws -> NTPServerConfiguration {
        let provider = MutableInMemoryProvider(initialValues: [
            "ntp_server.host": "localhost",
            "ntp_server.port": 123,
            "ntp_server.stratum": 1,
            "ntp_server.supported_version": 5,
            "ntp_server.supported_timescale": "UTC",
        ])
        let config = ConfigReader(provider: provider)
        return try NTPServerConfiguration(config: config)
    }

    // Stub remove need to impact the local system clock
    struct UpstreamStub: UpstreamSyncSource {
        let leap: LeapIndicator
        var dispersion: NTPDuration = .zero
        var rootDelay: NTPDuration { get async { .zero } }
        var leapIndicator: LeapIndicator { get async { leap } }
        func rootDispersion(at time: Timestamp64) async -> NTPDuration { dispersion }
    }

    // This useful function allows us to duplicate a variable and set some things in one shot.
    // Kind of useful in testing, but maybe should be avoided in actual running code since we
    // can afford the performance cost here.
    // - SeeAlso: https://forums.swift.org/t/33134/7
    func with<T>(_ t: T, _ body: (inout T) throws -> Void) rethrows -> T {
        var t = t
        try body(&t)
        return t
    }

    @Test("requests for unsupported features/versions are ignored")
    func testNTPRequestChecks() async throws {
        let req = NTPv5Packet.default
        let processor = try NTPServerProcessor(config: boilerPlateConfiguration())
        let tests: [NTPv5Packet] = [
            with(req) { $0.version = 4 },
            with(req) { $0.mode = .response },
            with(req) { $0.timescale = .TAI },
        ]

        for t in tests {
            #expect(await processor.handleRequest(t) == nil)
        }

    }

    @Test("the NTP server processor does set time fields correctly")
    func timestampsSet() async throws {
        let req = NTPv5Packet.default
        let processor = try NTPServerProcessor(config: boilerPlateConfiguration())
        let res = await processor.handleRequest(req)
        #expect(res != nil)
        #expect(res!.receiveTimestamp > .zero)
        #expect(res!.transmitTimestamp > .zero)
        #expect(res!.poll == 6)
    }

    @Test("Synchronisation flag tracks usable timestamps, not leap knowledge")
    func synchronisationFlagSet() async throws {
        let config = try boilerPlateConfiguration()
        let req = NTPv5Packet.default

        let synced = NTPServerProcessor(config: config, upstreamSource: UpstreamStub(leap: .normal))
        let syncRes = await synced.handleRequest(req)
        #expect(syncRes!.flags.contains(.synchronized))
        #expect(syncRes!.leapIndicator == .normal)

        // A source that cannot tell us about leap seconds such as GPS can still provide
        // usable timestamps, so it is synchronised with an unknown leap status.
        let leapUnaware = NTPServerProcessor(config: config, upstreamSource: UpstreamStub(leap: .unknown))
        let leapUnawareRes = await leapUnaware.handleRequest(req)
        #expect(leapUnawareRes!.flags.contains(.synchronized))
        #expect(leapUnawareRes!.leapIndicator == .unknown)

        let standalone = NTPServerProcessor(config: config)
        let standaloneRes = await standalone.handleRequest(req)
        #expect(!standaloneRes!.flags.contains(.synchronized))
        #expect(standaloneRes!.leapIndicator == .unknown)
    }

    @Test("Synchronisation status is not announced whilst dispersion is out of bound")
    func highDispersionImpactsSynchronisation() async throws {
        let config = try boilerPlateConfiguration()
        let req = NTPv5Packet.default
        let vague = NTPServerProcessor(
            config: config,
            upstreamSource: UpstreamStub(leap: .normal, dispersion: NTPDuration(seconds: 12.0))
        )
        let res = await vague.handleRequest(req)
        #expect(!res!.flags.contains(.synchronized))
        #expect(res!.leapIndicator == .normal)
        #expect(res!.rootDispersion.toNTPDuration() > NTPDuration(seconds: 1.0))
    }

    @Test("Responses report a measured clock precision rather than the one second default")
    func precisionIsMeasured() async throws {
        let config = try boilerPlateConfiguration()
        let res = await NTPServerProcessor(config: config).handleRequest(NTPv5Packet.default)
        // Assuming a real clock does better than millisecond resolution,
        // a plain 0 means we never set it.
        #expect(res!.precision < -10)
    }
}
