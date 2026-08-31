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
/// - Note: This does not perform any logic or work that is specific to NTP.
public struct Clock: RawRepresentable {

    /// The underlying `clockid_t` this instance wraps
    public var rawValue: ClockId

    /// `clock_id` type
    public typealias ClockId = clockid_t

    /// `timespec` data structure
    ///
    /// This comprises of two values:
    /// * `tv_sec` whole seconds from a given epoch based on the ``ClockId``
    /// * `tv_nsec` subsequent nanoseconds
    public typealias TimeSpec = timespec

    /// `timeval` data structure
    ///
    /// This comprises of two values:
    /// * `tv_sec` whole seconds
    /// * `tv_usec` microseconds
    public typealias TimeVal = timeval

    /// Wrap a raw `clockid_t`.
    ///
    /// - Parameter rawValue: A clock identifier the platform recognises
    public init(rawValue: ClockId) {
        self.rawValue = rawValue
    }
}

extension Clock {

    /// `CLOCK_MONOTONIC` is a monotonic clock which always increments, even when the system is asleep.
    public static var monotonic: ClockId { Clock(rawValue: CLOCK_MONOTONIC).rawValue }

    /// `CLOCK_REALTIME` is the system wall time
    ///
    /// This matches the return value of `gettimeofday(2)`.
    public static var realtime: ClockId { Clock(rawValue: CLOCK_REALTIME).rawValue }

    /// Get current system time
    ///
    /// This function wraps `clock_gettime`.
    ///
    /// - Parameters:
    ///   - id: The clock ID/type
    ///   - tp: The timespec struct to update.
    /// - Returns: An integer where 0 is success, and a -1 indicates an error.
    public static func sys_clock_gettime(_ id: Clock.ClockId, _ tp: UnsafeMutablePointer<TimeSpec>) -> CInt {
        clock_gettime(id, tp)
    }

    /// Set the clock to the given time
    ///
    /// This function wraps `clock_settime`.
    ///
    /// - Parameters:
    ///   - id: The clock ID/type
    ///   - tp: The timespec struct to update.
    /// - Returns: An integer where 0 is success, and a -1 indicates an error.
    public static func sys_clock_settime(_ id: Clock.ClockId, _ tp: UnsafeMutablePointer<TimeSpec>) -> CInt {
        clock_settime(id, tp)
    }

    /// Gradually adjust system time
    ///
    /// This function wraps `adjtime`.
    /// - Parameters:
    ///   - delta: Amount to adjust the clock
    ///   - oldDelta: Returns the amount of time remaining from any previous incomplete adjustments.
    /// - Returns: An integer where 0 is success, and a -1 indicates an error.
    public static func sys_adjtime(
        _ delta: UnsafePointer<Clock.TimeVal>,
        _ oldDelta: UnsafeMutablePointer<Clock.TimeVal>
    ) -> CInt {
        adjtime(delta, oldDelta)
    }

    /// The finest interval the machine's clock can distinguish, in seconds.
    ///
    /// This is measured once, because it cannot change whilst running as it's a property of the
    /// machine.
    public static let systemResolution: Double = measureResolution()

    /// Measure the interval the machine's clock can distinguish.
    ///
    /// `clock_getres` is specifically avoided because on Linux it reports the nominal of one
    /// nanosecond, rather than making an observation.
    ///
    /// - Parameter samples: Number of clock reads to take
    /// - Returns: The smallest interval observed, or zero if the clock can't be read
    public static func measureResolution(samples: Int = 256) -> Double {
        var previous = TimeSpec()
        guard Clock.sys_clock_gettime(Clock.realtime, &previous) == 0 else { return 0 }
        var smallest = Double.greatestFiniteMagnitude
        for _ in 0..<samples {
            var current = TimeSpec()
            guard Clock.sys_clock_gettime(Clock.realtime, &current) == 0 else { continue }
            let delta =
                Double(current.tv_sec - previous.tv_sec)
                + Double(current.tv_nsec - previous.tv_nsec) / 1_000_000_000
            previous = current
            if delta > 0, delta < smallest { smallest = delta }
        }
        return smallest < .greatestFiniteMagnitude ? smallest : 0
    }
}

extension Clock.TimeSpec {

    /// Subtract two `Clock.TimeSpec` values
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
/// Unlike ``Clock``, this code performs very simple NTP-specific logic, but also accesses low-level
/// system calls.
public typealias TimeX = timex

extension TimeX {

    /// If a leap second is upcoming (i.e. in the immediate future).
    public enum LeapSecondPending: Sendable {
        /// No known upcoming leap second
        case none
        /// An additional leap second will be inserted
        case insertSecond
        /// A second will be subtracted
        case deleteSecond
    }

    /// Adjust system time
    ///
    /// This function wraps `adjtimex`, exposed publicly for external users of this library.
    /// - Parameter buf: Fields to apply, selected by `buf.modes`. The kernel will write the the
    ///                  current clock state back into the same structure.
    /// - Returns: Clock state (0-5) on success, or -1 on error.
    public static func sys_adjtimex(_ buf: UnsafeMutablePointer<TimeX>) -> CInt {
        adjtimex(buf)
    }

    /// Get the current system clock frequency as ppm
    ///
    /// - Throws: When `adjtimex()` returns a negative value
    /// - Returns: The current frequency in ppm.
    public static func getFrequencyPPM() throws -> Double {
        var tx = TimeX()
        tx.modes = 0
        guard sys_adjtimex(&tx) >= 0 else {
            throw TimeXErrors.FrequencyGetError()
        }
        return Double(tx.freq) / 65536.0
    }

    /// Get the current system clock frequency offset as fractional frequency
    ///
    /// The kernel holds this value as ppm scaled by 2^16, thus resolution is approximately
    /// 0.0000153 ppm.
    ///
    /// - Throws: When `adjtimex()` returns a negative value
    /// - Returns: The current fractional frequency (seconds per second)
    public static func getFrequency() throws -> Double {
        try TimeX.getFrequencyPPM() / 1e6
    }

    /// Set the current system clock frequency offset
    ///
    /// On Linux since 2.6.26 the kernel clamps the frequency offset to ±500 ppm.
    ///
    /// - Parameter ppm: Frequency in ppm (parts per million)
    /// - Throws: When `adjtimex()` returns a negative value
    /// - Returns: Current time set on the clock
    public static func setFrequency(ppm: Double) throws -> Clock.TimeSpec {
        var tx = TimeX()
        // ADJ_NANO is required here to ensure correct resolution of `tx.time.tv_usec`, which may be
        // silently set to a different order of magnitude by the operating system, subsequently
        // causing issues in performing calculations.
        tx.modes = UInt32(ADJ_FREQUENCY | ADJ_NANO)
        tx.freq = Int(ppm * 65536.0)
        guard sys_adjtimex(&tx) >= 0 else {
            throw TimeXErrors.FrequencySetError()
        }

        #if os(anyAppleOS)
        // Darwin's timex struct has no `time` member, ntp_adjtime() doesn't return current time
        // the same way Linux's adjtimex() does.
        var ts = Clock.TimeSpec()
        guard Clock.sys_clock_gettime(Clock.realtime, &ts) == 0 else {
            throw TimeXErrors.FrequencySetError()
        }
        return ts
        #else
        return Clock.TimeSpec(tv_sec: tx.time.tv_sec, tv_nsec: tx.time.tv_usec)
        #endif
    }

    /// Set the current system clock frequency offset
    ///
    /// - Parameter freq: Frequency in seconds per second
    /// - Throws: When `adjtimex()` returns a negative value
    /// - Returns: Current time set on the clock
    /// - SeeAlso: ``setFrequency(ppm:)``
    public static func setFrequency(_ freq: Double) throws -> Clock.TimeSpec {
        try TimeX.setFrequency(ppm: freq * 1e6)
    }

    /// Disable NTP algorithm on the system.
    ///
    /// - Important: This function has a TOCTOU (time-of-check to time-of-use) risk - it's possible
    ///              another NTP client configured to synchronise the system clock running on the
    ///              system at the same time could modify state between our check and update,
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

    /// Mark the system clock as either being in synchronisation or not.
    ///
    /// The kernel's `STA_UNSYNC` flag tells the rest of the system whether the clock is currently
    /// being disciplined by a time source. ``disableNtpAlgorithm()`` raises it when we take control
    /// of the clock. This clears once a source is actually steering.
    ///
    /// - Important: This function has the same TOCTOU risk as ``disableNtpAlgorithm()``
    /// - Parameter synchronised: Whether the clock is currently synchronised to a time source
    /// - Throws: If read or update system calls fail
    public static func setSynchronised(_ synchronised: Bool) throws {
        var tx = TimeX()
        tx.modes = 0
        guard sys_adjtimex(&tx) >= 0 else { throw TimeXErrors.StatusReadError() }
        tx.modes = UInt32(ADJ_STATUS)
        if synchronised {
            tx.status &= ~Int32(STA_UNSYNC)
        } else {
            tx.status |= STA_UNSYNC
        }
        guard sys_adjtimex(&tx) >= 0 else { throw TimeXErrors.StatusUpdateError() }
    }

    /// Set a pending leap second to the system clock
    ///
    /// - Important: This function has a TOCTOU risk - in addition to clashing with another NTP
    ///              client running on the same system, a call to this and another function like
    ///              ``disableNtpAlgorithm()`` could have a race condition.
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
    ///   - estimatedError: Best estimate of the current clock error in microseconds
    ///   - maxError: Upper bound on the current clock error in microseconds.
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
    /// Splits a nanosecond count into whole seconds and remained, borrowing a second
    /// where needed so the nanosecond component is never negative.
    ///
    /// Separated out to facilitate testing.
    /// - Parameter totalNanoseconds: A nanosecond count which may be negative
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
        // Darwin has no ADJ_SETOFFSET - ntp_adjtime can't atomically step the clock by a given
        // delta, so instead we step it manually by reading the current time, add the offset, set
        // the absolute sum of those values.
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

        // Now adjust the clock, making a nanosecond adjustment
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
