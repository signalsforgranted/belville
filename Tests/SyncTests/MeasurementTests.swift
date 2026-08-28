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

struct MeasurementTests {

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
            precision: -20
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
            precision: -20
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
            precision: -20
        )
        #expect(result.offset == NTPDuration(Int64(-10) << 32))
        #expect(result.delay == NTPDuration(Int64(10) << 32))
    }

}
