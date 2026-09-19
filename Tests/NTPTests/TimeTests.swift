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
import Testing

@testable import NTP

struct NTPTimeTests {
    @Test("Timestam64 instantiation and conversion")
    func testNewTimestamp64() {
        let wireFormat = UInt64(17_072_852_848_556_718_998)
        let unixTime = Clock.TimeSpec(tv_sec: 1_766_094_517, tv_nsec: 737_262_462)

        let got = Timestamp64(wireFormat)
        #expect(got.fromNTPUTCtoTimeSpec().tv_sec == unixTime.tv_sec)
        #expect(got.fromNTPUTCtoTimeSpec().tv_nsec == unixTime.tv_nsec)

        let gotNtp = Timestamp64.fromTimeSpecToTimestamp64(unixTime)

        // Due to the fraction loss, the number is slightly... out.
        #expect(gotNtp.rawValue == 17_072_852_848_556_718_994)

        #expect(got.toSeconds() == 3_975_083_317)
    }

    @Test("Time32 instantiation")
    func testTime32() {
        // in case you're curious, it's 127.0.0.1 which is also conveniently a 32 bit value.
        let time32: UInt32 = 2_130_706_433
        let got = Time32(time32)
        #expect(got.seconds == 7)
        #expect(got.fraction == 251_658_241)
        #expect(got.toUInt32() == time32)
        #expect(throws: NTPTimeErrors.time32InvalidInput.self) {
            let _ = try Time32(seconds: 20, fraction: 1)
        }
        #expect(throws: NTPTimeErrors.time32InvalidInput.self) {
            let _ = try Time32(seconds: 2, fraction: time32)
        }
    }

    @Test("ShortTime handling")
    func testShortTime() {
        let shortTime: UInt32 = 2_130_706_433
        let got = ShortTime(shortTime)
        #expect(got.seconds == 32512)
        #expect(got.fraction == 1)
        #expect(got.toUInt32() == shortTime)
    }

    @Test("NTPDuration addition")
    func durationAdditionWithinRange() {
        let a = NTPDuration(5)
        let b = NTPDuration(2)
        #expect(a + b == NTPDuration(7))
        #expect(b < a)
    }

    @Test("NTPDuration converstion to seconds")
    func durationToSeconds() {
        let a = NTPDuration(seconds: 3.14)
        #expect(abs((a.toSeconds() - 3.14)) < 1e-9)
        #expect(NTPDuration.zero.toSeconds() == 0.0)
    }

    @Test("NTPDuration saturation")
    func durationAdditionSaturatesAtUpperBound() {
        let a = NTPDuration((.max - 1))
        let b = NTPDuration(2)

        #expect(a + b == .max)
    }

    @Test("NTPDuration addition at lower bound")
    func durationAdditionSaturatesAtLowerBound() {
        let a = NTPDuration(.min + 1)
        let b = NTPDuration(-2)

        #expect(a + b == NTPDuration(.min))
    }

    @Test("NTPDuration subtraction at lower bound")
    func durationSubtractionSaturatesAtLowerBound() {
        let a = NTPDuration(.min + 1)
        let b = NTPDuration(2)

        #expect(a - b == NTPDuration(.min))
    }

    @Test("NTPDuration subtraction at upper bound")
    func durationSubtractionSaturatesAtUpperBound() {
        let a = NTPDuration(.max - 1)
        let b = NTPDuration(-2)

        #expect(a - b == .max)
    }

    @Test("Durations convert to NTP's log2 precision value")
    func durationToPrecision() {
        #expect(NTPDuration(seconds: 1.0).toPrecision() == 0)
        #expect(NTPDuration(seconds: 0.5).toPrecision() == -1)
        #expect(NTPDuration(seconds: 60e-9).toPrecision() == -24)
        #expect(NTPDuration(seconds: 0).toPrecision() == 0)
    }

    @Test("subtracting timestamps where result is negative doesn't crash")
    func negativeHandledSubtractionOfTimestamp() {
        let earlier = Timestamp64(UInt64(5) << 32)
        let later = Timestamp64(UInt64(10) << 32)
        let delta = earlier - later
        #expect(delta == NTPDuration(Int64(-5) << 32))
        #expect(delta.toSeconds() < 0)
    }

}
