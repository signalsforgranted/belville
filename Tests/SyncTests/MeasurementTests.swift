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

import NTP
import Testing

@testable import Sync

struct TwoWayMeasurementTests {

    @Test("Symmetric round trip with no offset")
    func computeTwoWayValues() {
        let result = TwoWayMeasurement.compute(
            origin: Timestamp64(UInt64(0) << 32),
            receive: Timestamp64(UInt64(5) << 32),
            transmit: Timestamp64(UInt64(5) << 32),
            destination: Timestamp64(UInt64(10) << 32),
            roundTripDelay: NTPDuration(Int64(10) << 32),
            rootDelay: .zero,
            rootDispersion: .zero,
            leap: .normal,
            synchronised: true,
            precision: -20,
            stratum: 1
        )

        #expect(result.offset == .zero)
        #expect(result.delay == NTPDuration(Int64(10) << 32))
        #expect(result.localtime == Timestamp64(UInt64(10) << 32))
    }

    @Test("Positive offset when server clock is ahead")
    func positiveOffset() {
        let result = TwoWayMeasurement.compute(
            origin: Timestamp64(UInt64(0) << 32),
            receive: Timestamp64(UInt64(13) << 32),
            transmit: Timestamp64(UInt64(13) << 32),
            destination: Timestamp64(UInt64(10) << 32),
            roundTripDelay: NTPDuration(Int64(10) << 32),
            rootDelay: .zero,
            rootDispersion: .zero,
            leap: .normal,
            synchronised: true,
            precision: -20,
            stratum: 1
        )
        #expect(result.offset == NTPDuration(Int64(8) << 32))
        #expect(result.delay == NTPDuration(Int64(10) << 32))
    }

    @Test("Negative offset when client clock is ahead")
    func negativeOffset() {
        let result = TwoWayMeasurement.compute(
            origin: Timestamp64(UInt64(10) << 32),
            receive: Timestamp64(UInt64(5) << 32),
            transmit: Timestamp64(UInt64(5) << 32),
            destination: Timestamp64(UInt64(20) << 32),
            roundTripDelay: NTPDuration(Int64(10) << 32),
            rootDelay: .zero,
            rootDispersion: .zero,
            leap: .normal,
            synchronised: true,
            precision: -20,
            stratum: 1
        )
        #expect(result.offset == NTPDuration(Int64(-10) << 32))
        #expect(result.delay == NTPDuration(Int64(10) << 32))
    }

}
struct OneWayMeasurementTests {
    @Test("Pulse after the second boundary reports the clock as ahead")
    func pulseAfterBoundary() {
        let pulse = Timestamp64(UInt64(10) << 32 | (1 << 30))  // 10.25s
        let result = OneWayMeasurement.compute(pulse: pulse, rootDispersion: .zero, precision: -23)

        #expect(result.offset == NTPDuration(-(1 << 30)))  // -0.25s
        #expect(result.localtime == pulse)
        #expect(result.rootDelay == .zero)
        #expect(result.leap == .unknown)
        #expect(result.synchronised)
    }

    @Test("Pulse before the next boundary reports the clock as behind")
    func pulseBeforeBoundary() {
        let pulse = Timestamp64(UInt64(10) << 32 | (3 << 30))  // 10.75s
        let result = OneWayMeasurement.compute(pulse: pulse, rootDispersion: .zero, precision: -23)

        #expect(result.offset == NTPDuration(1 << 30))  // +0.25s
    }

    @Test("Pulse exactly on the boundary has no offset")
    func pulseOnBoundary() {
        let pulse = Timestamp64(UInt64(10) << 32)
        #expect(OneWayMeasurement.offset(of: pulse) == .zero)
    }

    @Test("Pulse exactly half a second out folds positive")
    func pulseAtHalfSecond() {
        let pulse = Timestamp64(UInt64(10) << 32 | (1 << 31))
        #expect(OneWayMeasurement.offset(of: pulse) == NTPDuration(1 << 31))
    }

    @Test("Correction moves the offset but not the measurement time")
    func correctionLeavesLocaltime() {
        let pulse = Timestamp64(UInt64(10) << 32 | (1 << 30))
        let result = OneWayMeasurement.compute(
            pulse: pulse,
            correction: NTPDuration(seconds: 0.001),
            rootDispersion: .zero,
            precision: -23
        )

        #expect(result.offset == NTPDuration(-(1 << 30)) + NTPDuration(seconds: 0.001))
        #expect(result.localtime == pulse)
    }
}
