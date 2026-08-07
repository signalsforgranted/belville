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
            "host": "localhost",
            "port": 123,
            "stratum": 1,
            "supported_version": 5,
            "supported_timescale": "UTC",
        ])
        let config = ConfigReader(provider: provider)
        return try NTPServerConfiguration(config: config)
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
        #expect(res!.poll == 64)
    }
}
