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
import Configuration
import NTP
import Sync
import Testing

@testable import NTPClient

struct ClientProcessorTests {

    @Test("Version 5 request construction sets cookie and extensions")
    func buildV5RequestSetsValues() throws {
        let processor = NTPClientProcessor(NTPClientOptions())
        let cookie: UInt64 = 0x5554_4330
        let request = processor.buildV5Request(clientCookie: cookie)
        #expect(request.version == NTPPacket.v5Request(clientCookie: cookie).version)
        #expect(request.extensions?.count == 3)
    }

    @Test("internalMeasurement() wires root delay and dispersion correctly")
    func internalMeasurementWiring() throws {
        let rootDelay = try Time32(seconds: 1, fraction: 0)
        let rootDispersion = try Time32(seconds: 3, fraction: 0)

        var packet = NTPPacket.v5Request
        packet.receiveTimestamp = Timestamp64(UInt64(2) << 32)
        packet.transmitTimestamp = Timestamp64(UInt64(2) << 32)

        packet.version = .v5(
            NTPPacket.NTPv5Fields(
                mode: .request,
                rootDelay: rootDelay,
                rootDispersion: rootDispersion,
                timescale: .UTC,
                era: 0,
                flags: NTPv5Flags([]),
                serverCookie: 0,
                clientCookie: 0
            )
        )
        packet.leapIndicator = .addSecond
        packet.precision = -18

        let response = NTPClientResponse(
            txTimestamp: Clock.TimeSpec(tv_sec: 2, tv_nsec: 0),
            rxTimestamp: Clock.TimeSpec(tv_sec: 2, tv_nsec: 0),
            roundTripDelay: NTPDuration(Int64(2) << 32),
            data: packet
        )

        let processor = NTPClientProcessor(NTPClientOptions())
        let measurement = processor.internalMeasurement(response)

        #expect(measurement.rootDelay == rootDelay.toNTPDuration())
        #expect(measurement.rootDispersion == rootDispersion.toNTPDuration())
        #expect(measurement.leap == .addSecond)
        #expect(measurement.precision == -18)
        #expect(measurement.localtime == Timestamp64.fromTimeSpecToTimestamp64(response.rxTimestamp))
    }
}
