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

    /// Calculate number of nanoseconds between two timestamps
    ///
    /// You should be using a timestamp generated with monotonic type, as others may be susceptible to
    /// going backwards.
    ///
    /// - Parameters:
    ///     - start: The earliest time
    ///     - end: The ending time
    /// - Returns: UInt64 with delta in nanoseconds
    public static func timeDelta(start: Clock.TimeSpec, end: Clock.TimeSpec) throws -> UInt64 {
        if start.tv_sec > end.tv_sec {
            throw ClockErrors.InvalidStartTime()
        }
        let startTime: UInt64 = UInt64((start.tv_sec * 1_000_000_000) + start.tv_nsec)
        let endTime: UInt64 = UInt64((end.tv_sec * 1_000_000_000) + end.tv_nsec)
        return endTime - startTime
    }
}

public protocol ClockError: Error, Equatable {}

public enum ClockErrors: Sendable {
    public struct InvalidStartTime: ClockError {}
}
