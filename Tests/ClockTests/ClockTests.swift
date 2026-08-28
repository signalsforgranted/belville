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

import Testing

@testable import Clock

// We have to import here as unistd.h and subsequently geteuid() needs to be loaded,
// as to ensure tests are not being run as a privileged user which could mess with
// the system clock.
#if os(macOS)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#else
#error("Unsupported platform!")
#endif

/// # Warning!
///
/// These tests assumes that the system clock is configured and _roughly_ accurate to recent wall time.
/// Environments where the clock is very out of date, reset, or unavailable will fail here. We test like this to confirm
/// access to the lower level APIs works, which is depended on by higher-level code.
struct ClockTests {

    @Test("clock_gettime binding is accessible and works")
    func get_timeIsAvailable() {
        var timespec = Clock.TimeSpec()
        let err = Clock.sys_clock_gettime(Clock.realtime, &timespec)
        #expect(err == 0)
        #expect(timespec.tv_sec > 1_277_078_400)  // Date of NTPv4 (RFC 5905) publication.
    }

    @Test("subtracting two Clock.Timespec values")
    func timeDeltaIsCorrect() throws {
        let start = Clock.TimeSpec(tv_sec: 500, tv_nsec: 20)
        let end = Clock.TimeSpec(tv_sec: 1000, tv_nsec: 40)
        #expect(end - start == 500_000_000_020)

        let startClamp = Clock.TimeSpec(tv_sec: 100, tv_nsec: 50)
        let endClamp = Clock.TimeSpec(tv_sec: 110, tv_nsec: 0)
        #expect(endClamp - startClamp == 9_999_999_950)
    }

}

struct TimeXTests {
    @Test("getFrequency is accessible")
    func getFrequency() throws {
        // We don't check the value because, well, who knows what your system is up to
        // at the time of running the test.
        let _ = try TimeX.getFrequency()
    }

    @Test("setFrequency fails without privileges", .enabled(if: geteuid() != 0))
    func setFrequencyRequiresPrivileges() {
        #expect(throws: TimeXErrors.FrequencySetError.self) {
            _ = try TimeX.setFrequency(0.0)
        }
    }

    @Test("normalisation of offset for stepping system clock rounds correctly")
    func normalistionOffsetRounding() {
        #expect(TimeX.normaliseOffset(0) == (0, 0), "Zero value")
        #expect(TimeX.normaliseOffset(1_500_000_000) == (1, 500_000_000), "Positive value")
        #expect(TimeX.normaliseOffset(-500_000_000) == (-1, 500_000_000), "Negative rollover")
        #expect(TimeX.normaliseOffset(-277_078_400) == (-1, 722_921_600), "Negative rollover")
        #expect(TimeX.normaliseOffset(-1_000_000_000) == (-1, 0), "Exact one second boundary")
    }
}
