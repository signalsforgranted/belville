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

import Configuration
import NTP

/// Minimal system-clock interface the controller steers.
///
/// This is to allow for several implementations to aid in testing. Every method except for
/// ``now()`` and ``getFrequency()`` changes the state of the clock and needs privilege.
/// `QueryOnlyClock` avoids this by making each applicable method a no-op.
public protocol NTPClock: Sendable {

    /// The clock's current time.
    func now() throws -> Timestamp64

    /// Set the clock's frequency offset.
    func setFrequency(_ freq: Double) throws -> Timestamp64

    /// Get the clock's current frequency offset.
    func getFrequency() throws -> Double

    /// Step the clock by a discrete amount.
    func stepClock(_ offset: NTPDuration) throws -> Timestamp64

    /// Tell the kernel's NTP algorithm that it no longer controls the clock.
    func disableNtpAlgorithm() throws

    /// Report how far the clock may have drifted.
    func errorEstimateUpdate(estimatedError: NTPDuration, maximumError: NTPDuration) throws

    /// Schedule or cancel an upcoming leap second.
    func statusUpdate(_ leap: LeapIndicator) throws

    /// Mark the system clock as synchronised or not.
    func setSynchronised(_ synchronised: Bool) throws
}

/// Configuration specific to the polling of each time source
///
/// This applies to all sources; per-server tuning is currently not possible.
public struct SourceConfig: Sendable {

    /// Minimum and maximum polling intervals
    public var pollIntervalLimits: PollIntervalLimits = .default

    /// Initial polling interval
    public var initialPollInterval: PollInterval = PollIntervalLimits.default.min

    /// Retry interval
    public var pollRetryInterval: Duration = .seconds(3)

    /// Check the polling exponent configuration value is in range
    ///
    /// - Parameters:
    ///   - config: Reader to extract value
    ///   - key: The configuration key to read
    ///   - fallback: Default value to use
    /// - Throws: If outside of range, i.e. less than 0, or greater than 127
    /// - Returns: The exponent
    static func readPollExponent(_ config: ConfigReader, forKey key: ConfigKey, default fallback: Int8) throws -> Int8 {
        let value = config.int(forKey: key, default: Int(fallback))
        if value > 127 || value < 0 {
            throw SourceConfigErrors.InvalidPollInterval()
        }
        return Int8(value)
    }

    /// Default configuration, polling between 16 and 1 024 seconds.
    public init() {}

    public init(config: ConfigReader) throws {
        let limits = SourceConfig.default.pollIntervalLimits
        let min = try Self.readPollExponent(config, forKey: "source.poll_interval_min", default: limits.min.exponent)
        let max = try Self.readPollExponent(config, forKey: "source.poll_interval_max", default: limits.max.exponent)
        if min > max {
            throw SourceConfigErrors.InvertedPollIntervalLimits()
        }

        self.pollIntervalLimits = PollIntervalLimits(
            min: PollInterval(exponent: min),
            max: PollInterval(exponent: max)
        )
        let initialPollInterval = try Self.readPollExponent(
            config,
            forKey: "source.initial_poll_interval",
            default: SourceConfig.default.initialPollInterval.exponent
        )
        if initialPollInterval < min || initialPollInterval > max {
            throw SourceConfigErrors.InitialPollIntervalOutOfRange()
        }
        self.initialPollInterval = PollInterval(exponent: initialPollInterval)
        self.pollRetryInterval = .seconds(
            config.int(
                forKey: "source.poll_retry_interval",
                default: Int(SourceConfig.default.pollRetryInterval.components.seconds)
            )
        )
    }

    public static let `default` = SourceConfig()
}

public protocol SourceConfigError: Error, Equatable {}

public enum SourceConfigErrors: Sendable {

    /// Polling interval is out of range, i.e. less than 0, or greater than 127.
    public struct InvalidPollInterval: SourceConfigError {}

    /// The minimum poll interval is greater than the maximum
    public struct InvertedPollIntervalLimits: SourceConfigError {}

    /// Initial poll interval exceeded minimum or maximum
    public struct InitialPollIntervalOutOfRange: SourceConfigError {}

}

/// A single incoming measurement from a source. Generic over `Delay` because two-way (NTP) sources
/// carry a measured `NTPDuration` round-trip delay, while one-way (e.g. PPS) sources carry no delay
/// information.
public struct InternalMeasurement<Delay> {
    public var delay: Delay
    public var offset: NTPDuration
    public var localtime: Timestamp64
    public var rootDelay: NTPDuration
    public var rootDispersion: NTPDuration
    public var leap: LeapIndicator
    public var synchronised: Bool
    public var precision: Int8
    public var stratum: UInt8

    public init(
        delay: Delay,
        offset: NTPDuration,
        localtime: Timestamp64,
        rootDelay: NTPDuration,
        rootDispersion: NTPDuration,
        leap: LeapIndicator,
        synchronised: Bool,
        precision: Int8,
        stratum: UInt8
    ) {
        self.delay = delay
        self.offset = offset
        self.localtime = localtime
        self.rootDelay = rootDelay
        self.rootDispersion = rootDispersion
        self.leap = leap
        self.synchronised = synchronised
        self.precision = precision
        self.stratum = stratum
    }
}

extension InternalMeasurement: Sendable where Delay: Sendable {}

public protocol InternalSourceController {
    associatedtype ControllerMessage
    associatedtype SourceMessage
    associatedtype MeasurementDelay

    mutating func handle(message: ControllerMessage)
    mutating func handle(measurement: InternalMeasurement<MeasurementDelay>) -> SourceMessage?
    func desiredPollInterval() -> PollInterval
    func observe() -> ObservableSourceTimedata
}

public struct PollInterval: Equatable, Comparable, Sendable {
    public let exponent: Int8

    public init(exponent: Int8) { self.exponent = exponent }

    public static let never = PollInterval(exponent: .max)

    public static func < (lhs: PollInterval, rhs: PollInterval) -> Bool {
        lhs.exponent < rhs.exponent
    }

    public func inc(_ limits: PollIntervalLimits) -> PollInterval {
        guard exponent < limits.max.exponent else { return limits.max }
        return PollInterval(exponent: exponent + 1)
    }

    public func dec(_ limits: PollIntervalLimits) -> PollInterval {
        guard exponent > limits.min.exponent else { return limits.min }
        return PollInterval(exponent: exponent - 1)
    }

    public func asDuration() -> NTPDuration {
        let baseShift = Int(exponent) + 32
        let shift = Swift.min(Swift.max(baseShift, 0), 62)
        return NTPDuration(Int64(1) << shift)
    }

}

public struct PollIntervalLimits: Equatable, Sendable {
    public var min: PollInterval
    public var max: PollInterval
    public init(
        min: PollInterval = PollInterval(exponent: 4),
        max: PollInterval = PollInterval(exponent: 10)
    ) {
        self.min = min
        self.max = max
    }
    public static let `default` = PollIntervalLimits()
}

/// A duration, in seconds.
public typealias TimeInterval = Double

/// Represents a sample of time and various values related to it
public struct TimeSnapshot: Sendable {

    /// Total delay accumulated from this clock back to the root of the synchronisation tree.
    public var rootDelay: NTPDuration = .zero

    /// Time which variance coefficients below are measured from.
    public var rootVarianceBaseTime: Timestamp64 = .zero

    /// Constant term of the root variance polynomial.
    public var rootVarianceBase: Double = 0

    /// Coefficient of elapsed seconds in the root variance polynomial.
    public var rootVarianceLinear: Double = 0

    /// Coefficient of the elapsed seconds squared in the root variance polynomial.
    public var rootVarianceQuadratic: Double = 0

    /// Coefficient of the elapsed seconds cubed in the root variance polynomial.
    public var rootVarianceCubic: Double = 0

    /// Whether a leap second is pending
    public var leapIndicator: LeapIndicator = .unknown

    /// Total of every step applied to the clock since this process commenced.
    public var accumulatedSteps: NTPDuration = .zero

    /// Limit applied to ``accumulatedSteps``, or `nil` for no limit.
    public var accumulatedStepsThreshold: NTPDuration?

    /// The source advertised as this clock's upstream, or `nil` if there's none.
    public var systemPeer: ClockId?

    /// This clock's stratum, derived from the system peer, or `nil` if there's none.
    public var stratum: UInt8?

    /// Create an empty snapshot, describing an unsynchronised clock.
    public init() {}

    /// Calculate the root dispersion
    ///
    /// - Parameter time: The time of sample
    /// - Returns: Computed root dispersion
    public func rootDispersion(at time: Timestamp64) -> NTPDuration {
        let dt = (time - rootVarianceBaseTime).toSeconds()
        let variance =
            rootVarianceBase
            + rootVarianceLinear * dt
            + rootVarianceQuadratic * dt * dt
            + rootVarianceCubic * dt * dt * dt / 3.0
        return NTPDuration(seconds: Swift.max(variance, 0).squareRoot())
    }
}
