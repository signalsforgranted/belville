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

import Clock
import Configuration
import NTP
import Sync
import Testing

@testable import NTPClient

struct ClientProcessorTests {

    static func makeDefaultConfig() throws -> NTPClientConfiguration {
        let configReader = ConfigReader(
            provider:
                MutableInMemoryProvider(initialValues: [
                    "server": "localhost",
                    "port": 123,
                ])
        )
        return try NTPClientConfiguration(config: configReader)
    }

    @Test("Version 5 request construction sets cookie and extensions")
    func buildV5RequestSetsValues() throws {
        let processor = NTPClientProcessor(config: try Self.makeDefaultConfig())
        let cookie: UInt64 = 0x5554_4330
        let request = processor.buildV5Request(clientCookie: cookie)
        #expect(request.clientCookie == cookie)
        #expect(request.extensions?.count == 3)
    }

    @Test("internalMeasurement() wires root delay and dispersion correctly")
    func internalMeasurementWiring() throws {
        let rootDelay = try Time32(seconds: 1, fraction: 0)
        let rootDispersion = try Time32(seconds: 3, fraction: 0)

        var packet = NTPv5Packet.default
        packet.receiveTimestamp = Timestamp64(UInt64(2) << 32)
        packet.transmitTimestamp = Timestamp64(UInt64(2) << 32)
        packet.rootDelay = rootDelay
        packet.rootDispersion = rootDispersion
        packet.leapIndicator = .addSecond
        packet.precision = -18

        let response = NTPClientResponse(
            txTimestamp: Clock.TimeSpec(tv_sec: 2, tv_nsec: 0),
            rxTimestamp: Clock.TimeSpec(tv_sec: 2, tv_nsec: 0),
            roundTripDelay: NTPDuration(Int64(2) << 32),
            data: packet
        )

        let processor = NTPClientProcessor(config: try Self.makeDefaultConfig())
        let measurement = processor.internalMeasurement(response)

        #expect(measurement.rootDelay == rootDelay.toNTPDuration())
        #expect(measurement.rootDispersion == rootDispersion.toNTPDuration())
        #expect(measurement.leap == .addSecond)
        #expect(measurement.precision == -18)
        #expect(measurement.localtime == Timestamp64.fromTimeSpecToTimestamp64(response.rxTimestamp))
    }
}
