//============================================================================//
// This source file is part of the Belville project.
//
// Copyright 2025- the Belville authors.
// Licensed under Apache License v2.0.
//
// See LICENSE.txt for license information.
//
// SPDX-License-Identifier: Apache-2.0
//============================================================================//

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
        var rootDelay: NTPDuration { get async { .zero } }
        var leapIndicator: LeapIndicator { get async { leap } }
        func rootDispersion(at time: Timestamp64) async -> NTPDuration { .zero }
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

    @Test("Synchronisation flag in responses only set when upstream is synchronised")
    func synchronisationFlagSet() async throws {
        let config = try boilerPlateConfiguration()
        let req = NTPv5Packet.default

        let synced = NTPServerProcessor(config: config, upstreamSource: UpstreamStub(leap: .normal))
        let syncRes = await synced.handleRequest(req)
        #expect(syncRes!.flags.contains(.synchronized))
        #expect(syncRes!.leapIndicator == .normal)

        let unsynced = NTPServerProcessor(config: config, upstreamSource: UpstreamStub(leap: .unknown))
        let unsyncedRes = await unsynced.handleRequest(req)
        #expect(!unsyncedRes!.flags.contains(.synchronized))

        let standalone = NTPServerProcessor(config: config)
        let standaloneRes = await standalone.handleRequest(req)
        #expect(!standaloneRes!.flags.contains(.synchronized))
        #expect(standaloneRes!.leapIndicator == .unknown)
    }
}
