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

import Configuration
import NTP

/// Minimal system-clock interface the controller steers.
///
/// This is to allow for several implementations to aid in testing.
public protocol NTPClock: Sendable {
    func now() throws -> Timestamp64
    func setFrequency(_ freq: Double) throws -> Timestamp64
    func getFrequency() throws -> Double
    func stepClock(_ offset: NTPDuration) throws -> Timestamp64
    func disableNtpAlgorithm() throws
    func errorEstimateUpdate(estimatedError: NTPDuration, maximumError: NTPDuration) throws
    func statusUpdate(_ leap: LeapIndicator) throws
}

/// Configuration specific to the polling of each time source
public struct SourceConfig: Sendable {

    /// Minimum and maximum polling intervals
    public var pollIntervalLimits: PollIntervalLimits = .default

    /// Initial polling interval
    public var initialPollInterval: PollInterval = PollIntervalLimits.default.min

    /// Retry interval
    public var pollRetryInterval: Duration = .seconds(3)

    public init() {}

    public init(config: ConfigReader) {
        self.pollIntervalLimits = PollIntervalLimits(
            min: PollInterval(
                exponent: Int8(
                    config.int(
                        forKey: "source.poll_interval_min",
                        default: Int(SourceConfig.default.pollIntervalLimits.min.exponent)
                    )
                )
            ),
            max: PollInterval(
                exponent: Int8(
                    config.int(
                        forKey: "source.poll_interval_max",
                        default: Int(SourceConfig.default.pollIntervalLimits.max.exponent)
                    )
                )
            )
        )
        self.initialPollInterval = PollInterval(
            exponent: Int8(
                config.int(
                    forKey: "source.initial_poll_interval",
                    default: Int(SourceConfig.default.initialPollInterval.exponent)
                )
            )
        )
        self.pollRetryInterval = .seconds(
            config.int(
                forKey: "poll_retry_interval",
                default: Int(SourceConfig.default.pollRetryInterval.components.seconds)
            )
        )
    }

    public static let `default` = SourceConfig()
}

/// A single incoming measurement from a source. Generic over `Delay`
/// because two-way (NTP) sources carry a measured `NTPDuration` round-trip
/// delay, while one-way (e.g. PPS) sources carry no delay information.
public struct InternalMeasurement<Delay> {
    public var delay: Delay
    public var offset: NTPDuration
    public var localtime: Timestamp64
    public var rootDelay: NTPDuration
    public var rootDispersion: NTPDuration
    public var leap: LeapIndicator
    public var precision: Int8

    public init(
        delay: Delay,
        offset: NTPDuration,
        localtime: Timestamp64,
        rootDelay: NTPDuration,
        rootDispersion: NTPDuration,
        leap: LeapIndicator,
        precision: Int8
    ) {
        self.delay = delay
        self.offset = offset
        self.localtime = localtime
        self.rootDelay = rootDelay
        self.rootDispersion = rootDispersion
        self.leap = leap
        self.precision = precision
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
        PollInterval(exponent: Swift.min(exponent + 1, limits.max.exponent))
    }

    public func dec(_ limits: PollIntervalLimits) -> PollInterval {
        PollInterval(exponent: Swift.max(exponent - 1, limits.min.exponent))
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

public typealias TimeInterval = Double

/// Represents a sample of time and various values related to it
public struct TimeSnapshot: Sendable {
    public var rootDelay: NTPDuration = .zero
    public var rootVarianceBaseTime: Timestamp64 = Timestamp64(0)
    public var rootVarianceBase: Double = 0
    public var rootVarianceLinear: Double = 0
    public var rootVarianceQuadratic: Double = 0
    public var rootVarianceCubic: Double = 0
    public var leapIndicator: LeapIndicator = .unknown
    public var accumulatedSteps: NTPDuration = .zero
    public var accumulatedStepsThreshold: NTPDuration?
    public init() {}

    /// Calcilate the root dispersion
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
