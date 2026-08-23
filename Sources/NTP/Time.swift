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

/// Timestamp64 is an NTP type used for timestamps, specifically for the transmit and receive values,
/// which are used for the base of all time aquisition and ongoing synchronisation.
///
/// NTP era information isn't carried within this data structure as it's always handled separately.
///
/// ## Epochs
///
/// Several epochs are important for us when performing calculations between various timescales:
///
/// |        Date       |    Offset     |   Epoch   |
/// |-------------------|---------------|-----------|
/// | January 1st, 1900 |             0 | NTP Era 0 |
/// | January 1st, 1970 | 2,208,988,800 | UNIX      |
/// | January 1st, 1972 | 2,272,060,800 | UTC       |
///
/// ## Sub-second resolution
///
/// NTP uses a fractional value (1/2^32) to represent sub-second values, and an unsigned 32bit integer
/// for whole seconds. When we convert between fractional second and integer based nanoseconds, there
/// is a tiny amount of precision loss that occurs in the conversion.
public struct Timestamp64: RawRepresentable, Equatable, Sendable, Comparable {
    public var rawValue: UInt64
    public init(rawValue: UInt64) { self.rawValue = rawValue }
    public init(_ rawValue: UInt64) { self.rawValue = rawValue }
}

extension Timestamp64 {

    /// The number of seconds between NTP epoch and UNIX epoch
    ///
    /// We calculate this by multiplying the number of seconds per day (86400)
    /// with the number of days per year by the number of years, and adding the
    /// number of years that are a leap year (17) as additional days, noting
    /// the year 1900 was **not** a leap year.
    static let NTPUnixOffset: UInt64 = (70 * 365 + 17) * 86400

    public static let zero = Timestamp64(0)

    /// Convert an NTP timestamp representing UTC to POSIX.
    ///
    /// - Returns: A TimeSpec struct
    public func fromNTPUTCtoTimeSpec() -> Clock.TimeSpec {
        let seconds = (self.rawValue >> 32) - Timestamp64.NTPUnixOffset
        let nseconds = (self.rawValue & 0xffff_ffff) * 1_000_000_000 / (1 << 32)
        return Clock.TimeSpec(
            tv_sec: Int(seconds),
            tv_nsec: Int(nseconds)
        )
    }

    /// Whole NTP seconds since NTP epoch
    /// - Note: Sub-second resolution is lost in the returned value.
    public func toSeconds() -> UInt64 {
        (self.rawValue >> 32)
    }

    /// Convert a TimeSpec into an Timestamp64
    ///
    /// - Parameters:
    ///     - timespec: A TimeSpec representing system time
    /// - Returns: A Timestamp64 value
    /// - Note: This conversion will result in fractional loss, thus values when cross-checked may vary.
    public static func fromTimeSpecToTimestamp64(_ timespec: Clock.TimeSpec) -> Timestamp64 {
        let seconds = UInt64(timespec.tv_sec) + Timestamp64.NTPUnixOffset
        let fraction_sec = (UInt64(timespec.tv_nsec) << 32) / 1_000_000_000
        return Timestamp64(seconds << 32 | fraction_sec)
    }

    public static func < (left: Timestamp64, right: Timestamp64) -> Bool {
        left.rawValue < right.rawValue
    }

    public static func + (left: Timestamp64, right: NTPDuration) -> Timestamp64 {
        Timestamp64(left.rawValue &+ UInt64(bitPattern: right.rawValue))
    }

    public static func += (left: inout Timestamp64, right: NTPDuration) {
        left = left + right
    }

    public static func - (left: Timestamp64, right: Timestamp64) -> NTPDuration {
        NTPDuration(Int64(bitPattern: left.rawValue &- right.rawValue))
    }
}

/// Time32 is used in NTP version 5 to represent root dispersal and delay.
///
/// It comprises of whole seconds in 4 bits, and 28 bits for fractional sub seconds.
// The maximum possible value is 16 seconds, and the resolution is approximately 3.7 nanoseconds.
public struct Time32: Sendable, Equatable {
    public let seconds: UInt8
    public let fraction: UInt32

    public init(_ time: UInt32) {
        self.seconds = UInt8(time >> 28)
        self.fraction = UInt32(time & 0x0fff_ffff)
    }

    public init(seconds: UInt8, fraction: UInt32) throws {
        // Maximum permitted value is 16 seconds
        if seconds > 15 || fraction > 268_435_455 {
            throw NTPTimeErrors.time32InvalidInput()
        }
        self.seconds = seconds
        self.fraction = fraction
    }

    /// Encode time for wire
    ///
    /// - Returns: A UInt32 representing the time
    public func toUInt32() -> UInt32 {
        (UInt32(self.seconds) << 28) | self.fraction
    }

    public func toNTPDuration() -> NTPDuration {
        let fractionBits = UInt64(self.fraction) << 4
        let rawValue = (Int64(self.seconds) << 32 | Int64(fractionBits))
        return NTPDuration(rawValue)
    }
}

/// Short time is used in NTP version 4 to represent root dispersal and delay.
///
/// Its value comprises of 16 bit unsigned value for seconds, 16 bit value for fractional sub seconds.
/// The maximum possible value is approximately 18 hours.
public struct ShortTime: Sendable, Equatable {
    public let seconds: UInt16
    public let fraction: UInt16

    public init(_ time: UInt32) {
        self.seconds = UInt16(time >> 16)
        self.fraction = UInt16(time & 0xffff)
    }

    public init(seconds: UInt16, fraction: UInt16) {
        self.seconds = seconds
        self.fraction = fraction
    }

    /// Encode time for wire
    ///
    /// - Returns: A UInt32 representing the time
    public func toUInt32() -> UInt32 {
        (UInt32(self.seconds) << 16) | UInt32(self.fraction)
    }
}

/// Represents a duration of time between two NTP ``Timestamp64`` times.
///
/// This type is not used on the wire, but is instead used when performing synchronisation functions.
public struct NTPDuration: Equatable, Comparable, Sendable {

    var rawValue: Int64

    public init(_ rawValue: Int64) {
        self.rawValue = rawValue
    }

    public static let zero = NTPDuration(0)
    public static let max = NTPDuration(.max)

    public init(seconds: Double) {
        precondition(!(seconds.isInfinite || seconds.isNaN))
        let whole = seconds.rounded(.down)
        let fraction = seconds - whole
        // TODO: This could be more succint?
        if let whole32Int = Int32(exactly: whole) {
            let fractionBits = Int64((fraction * Double(UInt32.max) + 1).rounded(.towardZero))
            self.rawValue = (Int64(whole32Int) << 32) | fractionBits
        } else if whole < Double(Int32.min) {
            self.rawValue = .min
        } else {
            self.rawValue = .max
        }
    }

    public init(nanoseconds: Int64) {
        var seconds = nanoseconds / 1_000_000_000
        var subsecNanos = nanoseconds % 1_000_000_000
        if subsecNanos < 0 {
            subsecNanos += 1_000_000_000
            seconds -= 1
        }
        let fractionBits = (UInt64(subsecNanos) << 32) / 1_000_000_000
        self.rawValue = (seconds << 32) | Int64(fractionBits)
    }
}

extension NTPDuration {

    public static func < (left: NTPDuration, right: NTPDuration) -> Bool {
        left.rawValue < right.rawValue
    }

    public static func >= (left: NTPDuration, right: Int) -> Bool {
        left.rawValue >= right
    }

    public static func + (left: NTPDuration, right: NTPDuration) -> NTPDuration {
        NTPDuration(left.saturatingAdd(right.rawValue))
    }

    public static func - (left: NTPDuration, right: NTPDuration) -> NTPDuration {
        NTPDuration(left.saturatingSubtract(right.rawValue))
    }

    public static func += (left: inout NTPDuration, right: NTPDuration) { left = left + right }
    public static func -= (left: inout NTPDuration, right: NTPDuration) { left = left - right }

    public static func / (left: NTPDuration, right: Int64) -> NTPDuration {
        NTPDuration(left.rawValue / right)
    }

    private func saturatingAdd(_ value: Int64) -> Int64 {
        let (result, overflow) = self.rawValue.addingReportingOverflow(value)
        return overflow ? (self.rawValue > 0 ? .max : .min) : result
    }

    private func saturatingSubtract(_ value: Int64) -> Int64 {
        let (result, overflow) = self.rawValue.subtractingReportingOverflow(value)
        return overflow ? (self.rawValue > 0 ? .max : .min) : result
    }

    /// Convert to a fractional number of seconds
    ///
    /// - Note: Unlike ``Timestamp64/toSeconds()``, sub-second information is preserved.
    public func toSeconds() -> Double {
        Double(self.rawValue) / (Double(UInt32.max) + 1)
    }

    /// Converts to a ``Time32``
    ///
    /// ``Time32`` can only represent non-negative values up to 16 seconds. Values outside of that
    /// range are saturated to ensure a response is sent even in degraded situations.
    public func toTime32() -> Time32 {
        let raw = Swift.max(self.rawValue, 0)
        let seconds = raw >> 32
        let fraction = UInt32(truncatingIfNeeded: raw & 0xffff_ffff)
        if seconds >= 16 { return Time32(0xffff_ffff) }
        let wireValue = (UInt32(seconds) << 28) | (fraction >> 4)
        return Time32(wireValue)
    }

    /// Convert value into a signed nanosecond count, using exact integer arithmetic
    public func toNanoseconds() -> Int64 {
        let seconds = self.rawValue >> 32
        let fractionBits = UInt64(UInt32(truncatingIfNeeded: self.rawValue))
        let fractionNanos = Int64((fractionBits * 1_000_000_000) / (UInt64(UInt32.max) + 1))
        return seconds * 1_000_000_000 + fractionNanos
    }

    public func abs() -> NTPDuration {
        NTPDuration(Swift.abs(rawValue))
    }

    public func max(_ other: NTPDuration) -> NTPDuration {
        Swift.max(self, other)
    }
}

public protocol NTPTimeError: Error, Equatable {}

public enum NTPTimeErrors: Sendable {

    /// When a Time32 is constructed with values too high
    public struct time32InvalidInput: NTPTimeError {}
}
