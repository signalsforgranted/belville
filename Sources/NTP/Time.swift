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

/// Primary representation of time
///
/// Timestamp64 is the main NTP timestamp format, specifically for the transmit and receive values,
/// which are used for the base of all time acquisition and ongoing synchronisation. It comprises of
/// a 32-bit integer for whole seconds, and a 32-bit integer which is a sub-second fractional
/// representation.
///
/// NTP era information is not carried within this data structure as it's always handled separately.
public struct Timestamp64: RawRepresentable, Equatable, Sendable, Comparable {
    /// The raw 64-bit wire representation: 32 bits of whole seconds, 32 bits of fraction.
    public var rawValue: UInt64

    /// Create a timestamp from its raw wire representation
    ///
    /// - Parameter rawValue: Raw format matching data from the wire
    public init(rawValue: UInt64) { self.rawValue = rawValue }

    /// Create a timestamp from its raw wire representation
    ///
    /// Shorthand for ``init(rawValue:)``.
    ///
    /// - Parameter rawValue: Raw format matching data from the wire
    public init(_ rawValue: UInt64) { self.rawValue = rawValue }
}

extension Timestamp64 {

    /// The number of seconds between NTP epoch and UNIX epoch
    ///
    /// The 70 years from 1900 (NTP epoch year) to 1970 comprises of 70 x 365 ordinary days,
    /// plus the 17 leap years between 1904 and 1968 as additional days, noting the year 1900
    /// was **not** a leap year. At 86 400 seconds per day this gives 2 208 988 800.
    static let NTPUnixOffset: UInt64 = (70 * 365 + 17) * 86400

    /// A timestamp representing an empty value (commonly used in requests).
    public static let zero = Timestamp64(0)

    /// Convert an NTP timestamp representing UTC to POSIX.
    ///
    /// - Returns: A `Clock.TimeSpec` struct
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

    /// Convert a `TimeSpec` into a ``Timestamp64``
    ///
    /// - Parameters:
    ///   - timespec: A `TimeSpec` representing system time
    /// - Returns: A ``Timestamp64`` value
    /// - Note: This conversion will result in fractional loss, thus values when cross-checked may vary.
    public static func fromTimeSpecToTimestamp64(_ timespec: Clock.TimeSpec) -> Timestamp64 {
        let seconds = UInt64(timespec.tv_sec) + Timestamp64.NTPUnixOffset
        let fraction_sec = (UInt64(timespec.tv_nsec) << 32) / 1_000_000_000
        return Timestamp64(seconds << 32 | fraction_sec)
    }

    /// Compare two timestamps by their raw values.
    ///
    /// - Note: Comparison is only valid within the same NTP era.
    public static func < (left: Timestamp64, right: Timestamp64) -> Bool {
        left.rawValue < right.rawValue
    }

    /// Offset a timestamp by a duration
    ///
    /// - Parameters:
    ///   - left: The timestamp to move
    ///   - right: The duration, which may be negative
    /// - Returns: The adjusted timestamp, wrapping at era boundaries
    public static func + (left: Timestamp64, right: NTPDuration) -> Timestamp64 {
        Timestamp64(left.rawValue &+ UInt64(bitPattern: right.rawValue))
    }

    /// Offset a timestamp by a duration in place.
    ///
    /// - Parameters:
    ///   - left: The timestamp to move
    ///   - right: The duration to add, which can be negative
    public static func += (left: inout Timestamp64, right: NTPDuration) {
        left = left + right
    }

    /// Calculate the duration between two timestamps.
    ///
    /// - Parameters:
    ///   - left: The later timestamp
    ///   - right: The earlier timestamp
    /// - Returns: An ``NTPDuration``, which may be negative if values are swapped
    public static func - (left: Timestamp64, right: Timestamp64) -> NTPDuration {
        NTPDuration(Int64(bitPattern: left.rawValue &- right.rawValue))
    }
}

/// Time32 is used in NTP version 5 to represent root dispersion and delay.
///
/// It comprises of whole seconds in 4 bits, and 28 bits for fractional sub-seconds.
/// The maximum possible value is just under 16 seconds, and the resolution is approximately 3.7 nanoseconds.
public struct Time32: Sendable, Equatable {

    /// Whole seconds, 0 - 15
    public let seconds: UInt8

    /// Fractional seconds, in units of 1/2^28
    public let fraction: UInt32

    /// Decode a value from the wire.
    ///
    /// - Parameter time: The 32-bit wire value.
    public init(_ time: UInt32) {
        self.seconds = UInt8(time >> 28)
        self.fraction = UInt32(time & 0x0fff_ffff)
    }

    /// Create a value from separate whole and fractional components.
    ///
    /// - Parameters:
    ///   - seconds: Whole seconds, 0 to 15
    ///   - fraction: Fractional seconds in units of 1/2^28, 0 to 268 435 455.
    /// - Throws: When either value exceeds its field width
    public init(seconds: UInt8, fraction: UInt32) throws {
        // Maximum permitted value is just under 16 seconds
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

    /// Convert to an ``NTPDuration``.
    ///
    /// - Returns: An ``NTPDuration`` holding the same value.
    public func toNTPDuration() -> NTPDuration {
        let fractionBits = UInt64(self.fraction) << 4
        let rawValue = (Int64(self.seconds) << 32 | Int64(fractionBits))
        return NTPDuration(rawValue)
    }
}

/// Short time is a 32-bit fixed-point type used in NTP version 4 to represent root dispersion and delay.
///
/// Its value comprises of a 16-bit unsigned value for seconds, and a 16-bit value for fractional sub-seconds.
/// The maximum possible value is approximately 18 hours, with a resolution of approximately 15 microseconds.
public struct ShortTime: Sendable, Equatable {

    /// Whole seconds
    public let seconds: UInt16

    /// Fractional seconds, in units of 1/2^16
    public let fraction: UInt16

    /// Decode a value from the wire.
    ///
    /// - Parameter time: The 32-bit wire value.
    public init(_ time: UInt32) {
        self.seconds = UInt16(time >> 16)
        self.fraction = UInt16(time & 0xffff)
    }

    /// Create a value from separate whole and fractional components.
    ///
    /// - Parameters:
    ///   - seconds: Whole seconds
    ///   - fraction: Fractional seconds
    /// - Note: Unlike ``Time32``, both fields fill their full width,
    ///         so overfilling cannot occur.
    public init(seconds: UInt16, fraction: UInt16) {
        self.seconds = seconds
        self.fraction = fraction
    }

    /// Convert to a `UInt32` value for the wire
    public func toUInt32() -> UInt32 {
        (UInt32(self.seconds) << 16) | UInt32(self.fraction)
    }

    /// Convert into an `NTPDuration`
    public func toNTPDuration() -> NTPDuration {
        NTPDuration(Int64(self.seconds) << 32 | Int64(self.fraction) << 16)
    }
}

/// Represents a duration of time between two NTP ``Timestamp64`` times.
///
/// This type is not used on the wire, but is instead used when performing synchronisation functions.
public struct NTPDuration: Equatable, Comparable, Sendable {

    var rawValue: Int64

    /// Create a duration from its raw fixed-point representation.
    ///
    /// - Parameter rawValue: A signed count in units of 1/2^32 seconds
    public init(_ rawValue: Int64) {
        self.rawValue = rawValue
    }

    /// A duration of no time.
    public static let zero = NTPDuration(0)

    /// The largest representable duration, used as the saturation bound.
    ///
    /// - Note: This is distinct from ``max(_:)``, which selects the larger of two values.
    public static let max = NTPDuration(.max)

    /// Create a duration from a fractional number of seconds.
    ///
    /// Values beyond the representable range saturate rather than trap.
    ///
    /// - Parameter seconds: A number of seconds, which may be negative
    /// - Precondition: `seconds` is neither infinite nor NaN
    public init(seconds: Double) {
        precondition(!(seconds.isInfinite || seconds.isNaN))
        let whole = seconds.rounded(.down)
        let fraction = seconds - whole
        // TODO: This could be more succint?
        if let whole32Int = Int32(exactly: whole) {
            let fractionBits = Int64((fraction * (Double(UInt32.max) + 1)).rounded(.towardZero))
            self.rawValue = (Int64(whole32Int) << 32) | fractionBits
        } else if whole < Double(Int32.min) {
            self.rawValue = .min
        } else {
            self.rawValue = .max
        }
    }

    /// Create a duration from a signed nanosecond count.
    ///
    /// - Parameter nanoseconds: A nanosecond count, which may be negative.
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

    /// Compare two durations
    public static func < (left: NTPDuration, right: NTPDuration) -> Bool {
        left.rawValue < right.rawValue
    }

    /// Compare against a raw fixed-point value.
    ///
    /// - Important: `right` is in raw 1/2^32-second units, not seconds. This is only
    ///              meaningful as a sign test against zero.
    public static func >= (left: NTPDuration, right: Int) -> Bool {
        left.rawValue >= right
    }

    /// Add two durations together, saturating instead of overflowing.
    public static func + (left: NTPDuration, right: NTPDuration) -> NTPDuration {
        NTPDuration(left.saturatingAdd(right.rawValue))
    }

    /// Subtract one duration from another, saturating instead of overflowing.
    public static func - (left: NTPDuration, right: NTPDuration) -> NTPDuration {
        NTPDuration(left.saturatingSubtract(right.rawValue))
    }

    /// Add a duration in place, saturating instead of overflowing.
    public static func += (left: inout NTPDuration, right: NTPDuration) { left = left + right }

    /// Subtract a duration in place, saturating instead of overflowing.
    public static func -= (left: inout NTPDuration, right: NTPDuration) { left = left - right }

    /// Divide a duration by a whole number.
    ///
    /// - Parameters:
    ///   - left: The duration to divide
    ///   - right: The divisor, which must not be zero
    /// - Returns: The quotient, truncated towards zero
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

    /// Convert to a ``Time32``
    ///
    /// Values outside of the supported range are saturated to ensure a response is sent even in
    /// degraded situations, and rounded up to the next representable value.
    public func toTime32() -> Time32 {
        let raw = Swift.max(self.rawValue, 0)
        let (rounded, overflow) = raw.addingReportingOverflow(0xf)
        return Time32(overflow ? .max : UInt32(clamping: rounded >> 4))
    }

    /// Convert to a ``ShortTime``
    ///
    /// Values outside of the supported range are saturated to ensure a response is sent even in
    /// degraded situations, and rounded up to the next representable value.
    public func toShortTime() -> ShortTime {
        let raw = Swift.max(self.rawValue, 0)
        let (rounded, overflow) = raw.addingReportingOverflow(0xffff)
        return ShortTime(overflow ? .max : UInt32(clamping: rounded >> 16))
    }

    /// Convert value into a signed nanosecond count, using exact integer arithmetic
    public func toNanoseconds() -> Int64 {
        let seconds = self.rawValue >> 32
        let fractionBits = UInt64(UInt32(truncatingIfNeeded: self.rawValue))
        let fractionNanos = Int64((fractionBits * 1_000_000_000) / (UInt64(UInt32.max) + 1))
        return seconds * 1_000_000_000 + fractionNanos
    }

    /// Convert the value as NTP's precision value.
    /// Returning a rounded log2 of seconds, rounded down and clamped.
    public func toPrecision() -> Int8 {
        let seconds = self.toSeconds()
        guard seconds > 0, seconds.isFinite else { return 0 }
        return Int8(clamping: seconds.exponent)
    }

    /// The magnitude of this duration, discarding its sign.
    public func abs() -> NTPDuration {
        NTPDuration(Swift.abs(rawValue))
    }

    /// The larger of this duration and another.
    ///
    /// - Parameter other: The duration to compare against.
    /// - Returns: Whichever of the two is larger
    /// - Note: This is distinct from ``max``, which represents a saturated value.
    public func max(_ other: NTPDuration) -> NTPDuration {
        Swift.max(self, other)
    }
}

public protocol NTPTimeError: Error, Equatable {}

public enum NTPTimeErrors: Sendable {

    /// When a ``Time32`` is constructed with values too high
    public struct time32InvalidInput: NTPTimeError {}
}
