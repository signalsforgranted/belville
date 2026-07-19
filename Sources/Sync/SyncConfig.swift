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

import NTP

/// Tuning parameters for the Kalman Filter.
///
/// All values here have defaults defined, in typical non-test running scenarios
/// these are not likely to be changed.
///
public struct KalmanConfig: Sendable {

    /// Probability bound below which we start moving towards decreasing
    /// our precision estimate.
    public var precisionLowProbability: Double = 1.0 / 3.0

    /// Probability above which we start moving towards increasing
    /// our precision estimate.
    public var precisionHighProbability: Double = 2.0 / 3.0

    /// Amount of hysteresis in changing the precision estimate.
    public var precisionHysteresis: Int = 16

    /// Amount a measurement contributes to the state, below which we start
    /// increasing the poll interval.
    public var pollIntervalLowWeight: Double = 0.4

    /// Amount a measurement contributes to the state, above which we start
    /// decreasing the poll interval.
    public var pollIntervalHeighWeight: Double = 0.6

    /// Amount of hysteresis in changing the poll interval.
    public var pollIntervalHysteresis: Int = 16

    /// Probability threshold for when a measurement is a significant outlier
    /// to prompt more frequent measurement.
    public var pollIntervalStepThreshold: Double = 1e-6

    /// Threshold above which measurements with a significantly larger delay
    /// are rejected.
    public var delayOutlierThreshold: Double = 5.0

    /// Initial estimate of clock wander of the local clock combination.
    public var initialWander: Double = 1e-8

    /// Maximum source uncertainty before we start disregarding the source.
    public var maximumSourceUncertainty: Double = 0.25

    /// Weight of statistical uncertainty when constructing overlap ranges.
    /// (standard deviations, 0+)
    public var rangeStatisticalWeight: Double = 2.0

    /// Weight of delay uncertainty when constructing overlap ranges.
    /// (weight, 0-1)
    public var rangeDelayWeight: Double = 0.25

    /// How far from 0 (in multiples of the uncertainty) the offset must be
    /// before we correct. (standard deviations, 0+)
    public var steerOffsetThreshold: Double = 2.0

    /// How many standard deviations remain after an offset correction.
    public var steerOffsetLeftover: Double = 1.0

    /// How far from 0 (in multiples of the uncertainty) the frequency
    /// estimate must be before we correct. (standard deviations, 0+)
    public var steerFrequencyThreshold: Double = 0.0

    /// How many standard deviations remain after a frequency correction.
    public var steerFrequencyLeftover: Double = 0.0

    /// Offset beyond which we step the clock instead of slewing. (seconds, 0+)
    public var stepThreshold: Double = 0.010

    /// Maximum frequency offset during a slew. (s/s)
    public var slewMaximumFrequencyOffset: Double = 200e-6

    /// Minimum duration of a slew. (s)
    public var slewMinimumDuration: Double = 8.0

    /// Absolute maximum frequency correction. (s/s)
    public var maximumFrequencySteer: Double = 495e-6

    /// Ignore a server's advertised dispersion when synchronising.
    public var ignoreServerDispersion: Bool = false

    /// Threshold for detecting external clock meddling.
    // TODO: Type adjustment here?
    public var meddlingThreshold: Double = 5.0

    init() {}

    // TODO: Put in ConfigReader based init() instead

}

public struct SynchronisationConfig: Sendable {
    public var minimumAgreeingSources: Int = 3
    public var startupStepPanicThreshold = StepThreshold()
    public var singleStepPanicThreshold = StepThreshold()
    public var accumulatedStepPanicThreshold: NTPDuration?
    public var warnOnJump: Bool = true
    public init() {}
    public static let `default` = SynchronisationConfig()
}

public struct StepThreshold: Sendable {
    public var forward: NTPDuration?
    public var backward: NTPDuration?
    public init(forward: NTPDuration? = nil, backward: NTPDuration? = nil) {
        self.forward = forward
        self.backward = backward
    }

    /// `true` when `change` does not exceed the configured threshold in its
    /// direction. A `nil` bound means "no limit in that direction".
    public func isWithin(_ change: NTPDuration) -> Bool {
        if change >= 0 {
            return forward.map { change <= $0 } ?? true
        } else {
            return backward.map { change.abs() <= $0 } ?? true
        }
    }
}
