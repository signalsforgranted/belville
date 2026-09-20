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

/// Tuning parameters for the Kalman Filter.
///
/// All values here have defaults defined, in typical non-test running scenarios
/// these are not likely to be changed.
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

    /// Seconds of clock movement the filter cannot account for.
    var meddlingThreshold: NTPDuration = NTPDuration(seconds: 5.0)

    /// How far a source's offset may be outside the agreed interval and still be used.
    var maximumPeriodicDisagreement: Double = 0.05

    /// Create a configuration with the default values for all parameters.
    public init() {}

    /// Create a configuration by reading `kalman.*` keys.
    ///
    /// - Parameter config: Reader to take values from, absent keys use default values.
    public init(config: ConfigReader) {
        self.precisionLowProbability = config.double(
            forKey: "kalman.precision_low_probability",
            default: KalmanConfig.default.precisionLowProbability
        )
        self.precisionHighProbability = config.double(
            forKey: "kalman.precision_high_probability",
            default: KalmanConfig.default.precisionHighProbability
        )
        self.precisionHysteresis = config.int(
            forKey: "kalman.precision_hysteresis",
            default: KalmanConfig.default.precisionHysteresis
        )
        self.precisionMinimumWeight = config.double(
            forKey: "kalman.precision_minimum_weight",
            default: KalmanConfig.default.precisionMinimumWeight
        )
        self.pollIntervalLowWeight = config.double(
            forKey: "kalman.poll_interval_low_weight",
            default: KalmanConfig.default.pollIntervalLowWeight
        )
        self.pollIntervalHighWeight = config.double(
            forKey: "kalman.poll_interval_high_weight",
            default: KalmanConfig.default.pollIntervalHighWeight
        )
        self.pollIntervalHysteresis = config.int(
            forKey: "kalman.poll_interval_hysteresis",
            default: KalmanConfig.default.pollIntervalHysteresis
        )
        self.pollIntervalStepThreshold = config.double(
            forKey: "kalman.poll_interval_step_threshold",
            default: KalmanConfig.default.pollIntervalStepThreshold
        )
        self.delayOutlierThreshold = config.double(
            forKey: "kalman.delay_outlier_threshold",
            default: KalmanConfig.default.delayOutlierThreshold
        )
        self.initialWander = config.double(
            forKey: "kalman.initial_wander",
            default: KalmanConfig.default.initialWander
        )
        self.initialFrequencyUncertainty = config.double(
            forKey: "kalman.initial_frequency_uncertainty",
            default: KalmanConfig.default.initialFrequencyUncertainty
        )
        self.maximumSourceUncertainty = config.double(
            forKey: "kalman.maximum_source_uncertainty",
            default: KalmanConfig.default.maximumSourceUncertainty
        )
        self.rangeStatisticalWeight = config.double(
            forKey: "kalman.range_statistical_weight",
            default: KalmanConfig.default.rangeStatisticalWeight
        )
        self.rangeDelayWeight = config.double(
            forKey: "kalman.range_delay_weight",
            default: KalmanConfig.default.rangeDelayWeight
        )
        self.steerOffsetThreshold = config.double(
            forKey: "kalman.steer_offset_threshold",
            default: KalmanConfig.default.steerOffsetThreshold
        )
        self.steerOffsetLeftover = config.double(
            forKey: "kalman.steer_offset_leftover",
            default: KalmanConfig.default.steerOffsetLeftover
        )
        self.steerFrequencyThreshold = config.double(
            forKey: "kalman.steer_frequency_threshold",
            default: KalmanConfig.default.steerFrequencyThreshold
        )
        self.steerFrequencyLeftover = config.double(
            forKey: "kalman.steer_frequency_leftover",
            default: KalmanConfig.default.steerFrequencyLeftover
        )
        self.stepThreshold = config.double(
            forKey: "kalman.step_threshold",
            default: KalmanConfig.default.stepThreshold
        )
        self.slewMaximumFrequencyOffset = config.double(
            forKey: "kalman.slew_maximum_frequency_offset",
            default: KalmanConfig.default.slewMaximumFrequencyOffset
        )
        self.slewMinimumDuration = config.double(
            forKey: "kalman.slew_minimum_duration",
            default: KalmanConfig.default.slewMinimumDuration
        )
        self.maximumFrequencySteer = config.double(
            forKey: "kalman.maximum_frequency_steer",
            default: KalmanConfig.default.maximumFrequencySteer
        )
        self.ignoreServerDispersion = config.bool(
            forKey: "kalman.ignore_server_dispersion",
            default: KalmanConfig.default.ignoreServerDispersion
        )
        self.meddlingThreshold = NTPDuration(
            seconds: config.double(
                forKey: "kalman.meddling_threshold",
                default: KalmanConfig.default.meddlingThreshold.toSeconds()
            )
        )
        self.maximumPeriodicDisagreement = config.double(
            forKey: "kalman.maximum_periodic_disagreement",
            default: KalmanConfig.default.maximumPeriodicDisagreement
        )
    }

    /// Default tuning, suitable for NTP use on the internet without adjustment.
    public static let `default` = KalmanConfig()

}
