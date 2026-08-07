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

import ClockPlatform

#if os(macOS)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#else
#error("Unsupported platform!")
#endif

/// Provide interfacing between lower level operating system clock and time types
///
/// - Note: This code does not perform any logic or work that is specific to NTP.
public struct Clock: RawRepresentable {

    public var rawValue: ClockId

    /// `clock_id` type
    ///
    public typealias ClockId = clockid_t

    /// `timespec` data structure
    ///
    /// This comprises of two values:
    /// * `tv_sec` which is whole seconds from a given epoch based on the ``ClockId``
    /// * `nv_sec` subsequent nano seconds
    public typealias TimeSpec = timespec

    /// `timeval` data structure
    ///
    /// This comprises of two values:
    /// * `tv_sec` which is whole seconds
    /// * `tv_usec` microseconds
    public typealias TimeVal = timeval

    public init(rawValue: ClockId) {
        self.rawValue = rawValue
    }
}

extension Clock {

    /// ``CLOCK_MONOTONIC`` is a monotonic clock which always increments, even when the system is asleep.
    public static var monotonic: ClockId { Clock(rawValue: CLOCK_MONOTONIC).rawValue }

    /// ``CLOCK_REALTIME`` is the system wall time, the same value as `gettimeofday(2)`.
    public static var realtime: ClockId { Clock(rawValue: CLOCK_REALTIME).rawValue }

    /// Get current system time
    ///
    /// This function wraps``clock_gettime``.
    ///
    /// - Parameters:
    ///     - id: The clock ID/type
    ///     - tp: The timespec struct to update.
    /// - Returns: An integer where 0 is success, and a -1 indicates an error.
    public static func sys_clock_gettime(_ id: Clock.ClockId, _ tp: UnsafeMutablePointer<TimeSpec>) -> CInt {
        clock_gettime(id, tp)
    }

    /// Set the clock to the given time
    ///
    /// This function wraps``clock_settime``.
    ///
    /// - Parameters:
    ///     - id: The clock ID/type
    ///     - tp: The timespec struct to update.
    /// - Returns: An integer where 0 is success, and a -1 indicates an error.
    public static func sys_clock_settime(_ id: Clock.ClockId, _ tp: UnsafeMutablePointer<TimeSpec>) -> CInt {
        clock_settime(id, tp)
    }

    /// Gradually adjust system time
    ///
    /// This function wraps ``adjtime``.
    ///
    /// - Parameters:
    ///     - delta: Amount to adjust the clock
    ///     - oldDelta: If not nil, this returns the amount of time remaining from any previous incomplete adjustments.
    public static func sys_adjtime(
        _ delta: UnsafePointer<Clock.TimeVal>,
        _ oldDelta: UnsafeMutablePointer<Clock.TimeVal>
    ) -> CInt {
        adjtime(delta, oldDelta)
    }
}

extension Clock.TimeSpec {

    /// Subtract two ``Clock.TimeSpec`` values
    ///
    /// - Parameters:
    ///   - left: Time further in the future
    ///   - right: Time back in the past
    /// - Returns: The delta in nanosecond resolution
    /// - Note: This value will be clamped.
    public static func - (left: Clock.TimeSpec, right: Clock.TimeSpec) -> UInt64 {
        let leftNanos = Int64(left.tv_sec) * 1_000_000_000 + Int64(left.tv_nsec)
        let rightNanos = Int64(right.tv_sec) * 1_000_000_000 + Int64(right.tv_nsec)
        return UInt64(Swift.max(leftNanos - rightNanos, 0))
    }
}

/// `timex` data structure
///
/// Unlike ``Clock``, this code performs very simple NTP-specific logic, but also accesses low-level system calls.
public typealias TimeX = timex

extension TimeX {

    /// If a leap second is upcoming (i.e. in the immediate future).
    public enum LeapSecondPending: Sendable {
        case none
        case insertSecond
        case deleteSecond
    }

    /// Adjust system time
    ///
    /// This function wraps ``adjtimex``, exposed publicly for external users of this library.
    public static func sys_adjtimex(_ buf: UnsafeMutablePointer<TimeX>) -> CInt {
        adjtimex(buf)
    }

    /// Get the current system clock frequency
    ///
    /// - Throws: When `adjtimex()` returns a non-zero return value
    /// - Returns: The current scaled frequency in ppm.
    public static func getFrequency() throws -> Double {
        var tx = TimeX()
        tx.modes = 0
        guard sys_adjtimex(&tx) >= 0 else {
            throw TimeXErrors.FrequencyGetError()
        }
        return Double(tx.freq) / 65536.0
    }

    /// Set the current system clock frequency offset
    ///
    /// For Linux versions from 2.6.26, values are clamped to between -32768000 and  +32768000.
    ///
    /// - Parameter ppm: Frequency in ppm (parts per million)
    /// - Throws: When `adjtimex()` returns a non-zero return value
    /// - Returns: Current time set on the clock
    public static func setFrequency(_ ppm: Double) throws -> Clock.TimeSpec {
        var tx = TimeX()
        // ADJ_NANO is required here to ensure correct resolution of tx.time.tv_usec,
        // which may be silently set to a different order of magnitude by the operating
        // system, subsequently causing issues in performing calculations.
        tx.modes = UInt32(ADJ_FREQUENCY | ADJ_NANO)
        tx.freq = Int(ppm * 65536.0)
        guard sys_adjtimex(&tx) >= 0 else {
            throw TimeXErrors.FrequencySetError()
        }

        #if os(macOS)  // TODO: use anyAppleOS?
        // Darwin's timex struct has no `time` memeber, ntp_adjtime() doesn't return
        // current time the same was Linux's adjtimex() does.
        var ts = Clock.TimeSpec()
        guard Clock.sys_clock_gettime(Clock.realtime, &ts) == 0 else {
            throw TimeXErrors.FrequencySetError()
        }
        return ts
        #else
        return Clock.TimeSpec(tv_sec: tx.time.tv_sec, tv_nsec: tx.time.tv_usec)
        #endif
    }

    /// Disable NTP algorithm on the system.
    ///
    /// - Important: This function has a TOCTOU risk - it's possible another NTP client
    ///              configured to synchronise the system clock running on the system at
    ///              the same time could modify state between our check and update,
    ///              leading to clashes between the two.
    /// - Throws: If read or update system calls fail
    public static func disableNtpAlgorithm() throws {
        var tx = TimeX()
        tx.modes = 0
        guard sys_adjtimex(&tx) >= 0 else {
            throw TimeXErrors.StatusReadError()
        }
        tx.modes = UInt32(ADJ_STATUS)
        tx.status |= STA_UNSYNC
        guard sys_adjtimex(&tx) >= 0 else {
            throw TimeXErrors.StatusUpdateError()
        }
    }

    /// Set a pending leap second to the system clock
    ///
    /// - Important: This function has a TOCTOU risk - in addition to clashing with
    ///              another NTP client running on the same system, a call to this and
    ///              another function like ``disableNtpAlgorithm()`` could have a race
    ///              condition.
    /// - Parameter adjustment: Either add, subtract, or perform no change
    /// - Throws: If read or update system calls fail
    public static func setPendingLeapSecond(_ adjustment: LeapSecondPending) throws {
        var tx = TimeX()
        tx.modes = 0
        guard sys_adjtimex(&tx) >= 0 else {
            throw TimeXErrors.StatusReadError()
        }
        tx.modes = UInt32(ADJ_STATUS)
        tx.status &= ~Int32(STA_INS | STA_DEL)
        switch adjustment {
        case .none: break
        case .insertSecond: tx.status |= STA_INS
        case .deleteSecond: tx.status |= STA_DEL
        }
        guard sys_adjtimex(&tx) >= 0 else {
            throw TimeXErrors.StatusUpdateError()
        }
    }

    /// Update the error estimation values
    ///
    /// - Parameters:
    ///   - estimatedError:
    ///   - maxError:
    /// - Throws: If the update system call fails
    public static func setErrorEstimations(estimatedError: Int, maxError: Int) throws {
        var tx = TimeX()
        tx.modes = UInt32(ADJ_ESTERROR | ADJ_MAXERROR)
        tx.esterror = estimatedError
        tx.maxerror = maxError
        guard sys_adjtimex(&tx) >= 0 else {
            throw TimeXErrors.EstimationUpdateError()
        }
    }

    /// Normalise total nanoseconds
    ///
    /// Separated out to facilitate testing.
    /// - Parameter totalNanoseconds:
    /// - Returns: Separate adjusted seconds and nanoseconds
    static func normaliseOffset(_ totalNanoseconds: Int64) -> (seconds: Int64, nanoseconds: Int64) {
        var seconds = totalNanoseconds / 1_000_000_000
        var nanoseconds = totalNanoseconds % 1_000_000_000
        if nanoseconds < 0 {
            nanoseconds += 1_000_000_000
            seconds -= 1
        }
        return (seconds, nanoseconds)
    }

    /// Step the system clock
    ///
    /// - Parameter offsetNanoseconds: Offset from the current time
    /// - Throws: If the system call fails
    /// - Returns: Current time as reported by the system clock
    public static func stepClock(_ offsetNanoseconds: Int64) throws -> Clock.TimeSpec {
        #if os(macOS)  // TODO: use anyAppleOS?
        // macOS has no ADJ_SETOFFSET - nts_adjtime can't atomically step the clock by a given delta,
        // so instead we step it manually by reading the current time, add the offset, set the absolute
        // sum of those values.
        var ts = Clock.TimeSpec()
        guard Clock.sys_clock_gettime(Clock.realtime, &ts) == 0 else {
            throw TimeXErrors.StepClockError()
        }
        let totalNanoseconds = Int64(ts.tv_sec) * 1_000_000_000 + Int64(ts.tv_nsec) + offsetNanoseconds
        let (seconds, nanoseconds) = normaliseOffset(totalNanoseconds)
        var newTs = Clock.TimeSpec(tv_sec: Int(seconds), tv_nsec: Int(nanoseconds))
        guard Clock.sys_clock_settime(Clock.realtime, &newTs) == 0 else {
            throw TimeXErrors.StepClockError()
        }
        return newTs

        #else
        let (seconds, nanoseconds) = normaliseOffset(offsetNanoseconds)

        // Now adjust the clock, making a nonosecond adjustment
        var tx = TimeX()
        tx.modes = UInt32(ADJ_SETOFFSET | ADJ_NANO)
        tx.time.tv_sec = Int(seconds)
        tx.time.tv_usec = Int(nanoseconds)
        guard sys_adjtimex(&tx) >= 0 else {
            throw TimeXErrors.StepClockError()
        }
        return Clock.TimeSpec(tv_sec: tx.time.tv_sec, tv_nsec: tx.time.tv_usec)
        #endif
    }

}

public protocol TimeXError: Error {}

public enum TimeXErrors: Sendable {

    /// When attempting to get the current system clock frequency
    public struct FrequencyGetError: TimeXError {}

    /// Attempting to set frequency fails
    public struct FrequencySetError: TimeXError {}

    /// When reading the status fails
    public struct StatusReadError: TimeXError {}

    /// When attempting to update the status fails
    public struct StatusUpdateError: TimeXError {}

    /// Updating error estimations fails
    public struct EstimationUpdateError: TimeXError {}

    /// Unable to step the system clock
    public struct StepClockError: TimeXError {}
}
