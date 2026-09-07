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
import Sync

/// Access and update the system clock.
///
/// All functions may throw if the underlying system call fails, this may be because it's
/// unsupported on the platform (and we failed to identify it during build), or because of
/// permissions being restricted to the process.
///
/// - SeeAlso:
///   - `TimeX` for further descriptions of each of the functions
public struct SystemClock: NTPClock {

    public func now() throws -> Timestamp64 {
        var now = Clock.TimeSpec()
        guard Clock.sys_clock_gettime(Clock.realtime, &now) >= 0 else {
            throw SystemClockErrors.ClockQueryFailure()
        }
        return Timestamp64.fromTimeSpecToTimestamp64(now)
    }

    public func setFrequency(_ freq: Double) throws -> Timestamp64 {
        let timestamp = try TimeX.setFrequency(freq)
        return Timestamp64.fromTimeSpecToTimestamp64(timestamp)
    }

    public func getFrequency() throws -> Double {
        try TimeX.getFrequency()
    }

    public func stepClock(_ offset: NTPDuration) throws -> Timestamp64 {
        let result = try TimeX.stepClock(offset.toNanoseconds())
        return Timestamp64.fromTimeSpecToTimestamp64(result)
    }

    public func disableNtpAlgorithm() throws {
        try TimeX.disableNtpAlgorithm()
    }

    public func errorEstimateUpdate(estimatedError: NTPDuration, maximumError: NTPDuration) throws {
        let estimatedMicroseconds = Int((estimatedError.toSeconds() * 1_000_000).rounded())
        let maximumMicroseconds = Int((maximumError.toSeconds() * 1_000_000).rounded())
        try TimeX.setErrorEstimations(estimatedError: estimatedMicroseconds, maxError: maximumMicroseconds)
    }

    public func statusUpdate(_ leap: LeapIndicator) throws {
        // Only insertion and deletion can trigger a pending change, if value is
        // LeapIndicator.unknown, we don't touch it.
        let pendingLeap: TimeX.LeapSecondPending =
            switch leap {
            case .addSecond: .insertSecond
            case .subtractSecond: .deleteSecond
            default: .none
            }
        try TimeX.setPendingLeapSecond(pendingLeap)
    }

    public func setSynchronised(_ synchronised: Bool) throws {
        try TimeX.setSynchronised(synchronised)
    }
}

public protocol SystemClockError: Error {}

public enum SystemClockErrors: Sendable {
    /// If accessing the current time fails
    public struct ClockQueryFailure: SystemClockError {}
}

/// A read-only interface to the system clock
///
/// This is useful in scenarios where we need to test components or the system, or otherwise just
/// run the client without affecting the system clock. Functions which require a return value will
/// read the system time, but _never_ change anything.
public struct QueryOnlyClock<Wrapped: NTPClock>: NTPClock {

    let wrapped: Wrapped

    public func now() throws -> NTP.Timestamp64 { try wrapped.now() }

    public func getFrequency() throws -> Double { try wrapped.getFrequency() }

    public func setFrequency(_ freq: Double) throws -> NTP.Timestamp64 { try wrapped.now() }

    public func stepClock(_ offset: NTP.NTPDuration) throws -> NTP.Timestamp64 { try wrapped.now() }

    public func disableNtpAlgorithm() throws {}

    public func errorEstimateUpdate(estimatedError: NTP.NTPDuration, maximumError: NTP.NTPDuration) throws {}

    public func statusUpdate(_ leap: NTP.LeapIndicator) throws {}

    public func setSynchronised(_ synchronised: Bool) throws {}

}
