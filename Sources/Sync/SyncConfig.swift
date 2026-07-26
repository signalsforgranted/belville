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
    /// our precision estimate. (probability, 0-1)
    var precisionLowProbability: Double = 1.0 / 3.0

    /// Probability bound above which we start moving towards increasing
    /// our precision estimate. (probability, 0-1)
    var precisionHighProbability: Double = 2.0 / 3.0

    /// Amount of hysteresis in changing the precision estimate. (count, 1+)
    var precisionHysteresis: Int = 16

    /// Lower bound on the amount of effect our precision estimate has on
    /// the total noise estimate before we allow decreasing the precision
    /// estimate. (weight, 0-1)
    var precisionMinimumWeight: Double = 0.1

    /// Amount a measurement contributes to the state, below which we start
    /// increasing the poll interval. (weight, 0-1)
    var pollIntervalLowWeight: Double = 0.4

    /// Amount a measurement contributes to the state, above which we start
    /// decreasing the poll interval. (weight, 0-1)
    var pollIntervalHighWeight: Double = 0.6

    /// Amount of hysteresis in changing the poll interval. (count, 1+)
    var pollIntervalHysteresis: Int = 16

    /// Probability threshold for when a measurement is a significant
    /// enough outlier to prompt more frequent measurement. (probability, 0-1)
    var pollIntervalStepThreshold: Double = 1e-6

    /// Threshold (in standard deviations) above which measurements with a
    /// significantly larger network delay are rejected.
    var delayOutlierThreshold: Double = 5.0

    /// Initial estimate of clock wander of the local/source clock
    /// combination. (s/s^2)
    var initialWander: Double = 1e-8

    /// Initial uncertainty of the frequency difference between our clock
    /// and the source's. (s/s)
    var initialFrequencyUncertainty: Double = 100e-6

    /// Maximum source uncertainty before we start disregarding it. (seconds)
    var maximumSourceUncertainty: Double = 0.250

    /// Weight of statistical uncertainty when constructing overlap ranges.
    /// (standard deviations, 0+)
    var rangeStatisticalWeight: Double = 2.0

    /// Weight of delay uncertainty when constructing overlap ranges.
    /// (weight, 0-1)
    var rangeDelayWeight: Double = 0.25

    /// How far from 0 (in multiples of the uncertainty) the offset must be
    /// before we correct. (standard deviations, 0+)
    var steerOffsetThreshold: Double = 2.0

    /// How many standard deviations remain after an offset correction.
    var steerOffsetLeftover: Double = 1.0

    /// How far from 0 (in multiples of the uncertainty) the frequency
    /// estimate must be before we correct. (standard deviations, 0+)
    var steerFrequencyThreshold: Double = 0.0

    /// How many standard deviations remain after a frequency correction.
    var steerFrequencyLeftover: Double = 0.0

    /// Offset beyond which we step the clock instead of slewing. (seconds, 0+)
    var stepThreshold: Double = 0.010

    /// Maximum frequency offset during a slew. (s/s)
    var slewMaximumFrequencyOffset: Double = 200e-6

    /// Minimum duration of a slew. (s)
    var slewMinimumDuration: Double = 8.0

    /// Absolute maximum frequency correction. (s/s)
    var maximumFrequencySteer: Double = 495e-6

    /// Ignore a server's advertised dispersion when synchronising.
    var ignoreServerDispersion: Bool = false

    /// Threshold for detecting external clock meddling.
    var meddlingThreshold: NTPDuration = NTPDuration(seconds: 5.0)

    init() {}

    // TODO: Put in ConfigReader based init() instead

}

public struct SynchronisationConfig: Sendable {
    var minimumAgreeingSources: Int = 3
    var startupStepPanicThreshold = StepThreshold()
    var singleStepPanicThreshold = StepThreshold()
    var accumulatedStepPanicThreshold: NTPDuration?
    var warnOnJump: Bool = true
    public init() {}
    public static let `default` = SynchronisationConfig()
}

public struct StepThreshold: Sendable {
    var forward: NTPDuration?
    var backward: NTPDuration?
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
