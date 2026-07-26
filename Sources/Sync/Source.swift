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

#if os(macOS)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#else
#error("Unsupported platform!")
#endif

/// A single incoming measurement from a source. Generic over `Delay`
/// because two-way (NTP) sources carry a measured `NTPDuration` round-trip
/// delay, while one-way (e.g. PPS) sources carry no delay information at
/// all (`Void`).
struct InternalMeasurement<Delay> {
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

public struct ObservableSourceTimedata {
    public var offset: NTPDuration
    public var uncertainty: NTPDuration
    public var delay: NTPDuration
    public var remoteDelay: NTPDuration
    public var remoteUncertainty: NTPDuration
    public var lastUpdate: Timestamp64
}

/// How a source estimates its own measurement noise. Two-way sources
/// derive it from an `AveragingBuffer` of observed round-trip delays;
/// one-way sources use a caller-supplied fixed estimate (`FixedMeasurementNoise`).
protocol MeasurementNoiseEstimator {
    associatedtype MeasurementDelay
    mutating func update(_ delay: MeasurementDelay)
    func noiseEstimate() -> Double
    func isOutlier(_ delay: MeasurementDelay, threshold: Double) -> Bool
    func preprocess(_ delay: MeasurementDelay) -> MeasurementDelay
    func reset() -> Self
    /// Used to build a `SourceSnapshot` while still in the initial
    /// (pre-filter) averaging phase.
    func maxRoundtrip(samples: Int) -> Double?
    func delayMean() -> Double
}

/// Rolling buffer of the last 8 samples, used both for initial-phase offset
/// averaging and for round-trip-delay-based noise estimation.
public struct AveragingBuffer {
    public var data: [Double]
    public var nextIndex: Int

    public init() {
        data = Array(repeating: 0.0, count: 8)
        nextIndex = 0
    }

    public func mean() -> Double { data.reduce(0, +) / Double(data.count) }

    public func variance() -> Double {
        let m = mean()
        return data.reduce(0) { $0 + sqr($1 - m) } / Double(data.count - 1)
    }

    public mutating func update(_ value: Double) {
        data[nextIndex] = value
        nextIndex = (nextIndex + 1) % data.count
    }
}

/// Large frequency uncertainty during initialization: early on, there's
/// essentially no information about frequency.
private let initializationFreqUncertainty = 100.0

extension AveragingBuffer: MeasurementNoiseEstimator {
    public typealias MeasurementDelay = NTPDuration
    private static let minDelay = NTPDuration(seconds: 0)  // 2^-18s floor in Rust; simplified here

    public mutating func update(_ delay: NTPDuration) { update(delay.toSeconds()) }
    public func noiseEstimate() -> Double { variance() / 4.0 }
    public func isOutlier(_ delay: NTPDuration, threshold: Double) -> Bool {
        (delay.toSeconds() - mean()) > threshold * variance().squareRoot()
    }
    public func preprocess(_ delay: NTPDuration) -> NTPDuration { delay.max(Self.minDelay) }
    public func reset() -> AveragingBuffer { AveragingBuffer() }
    public func maxRoundtrip(samples: Int) -> Double? {
        data.prefix(samples).max()
    }
    public func delayMean() -> Double { mean() }
}

/// Fixed (non-adaptive) noise estimate for one-way sources, which have no
/// round-trip delay to measure noise from.
public struct FixedMeasurementNoise {
    public var precision: Double
    public var accuracy: Double
    public init(precision: Double, accuracy: Double) {
        self.precision = precision
        self.accuracy = accuracy
    }
}

extension FixedMeasurementNoise: MeasurementNoiseEstimator {
    public typealias MeasurementDelay = Void
    public mutating func update(_ delay: Void) {}
    public func noiseEstimate() -> Double { precision }
    public func isOutlier(_ delay: Void, threshold: Double) -> Bool { false }
    public func preprocess(_ delay: Void) {}
    public func reset() -> FixedMeasurementNoise { self }
    public func maxRoundtrip(samples: Int) -> Double? { Swift.max(1.0, accuracy) }
    public func delayMean() -> Double {
        // Compensates for the low delay weight; accuracy doesn't map
        // directly to delay the way round-trip time does.
        4.0 * accuracy
    }
}

/// Pre-filter phase: accumulates 8 samples via simple averaging before
/// handing off to the full Kalman filter (`SourceFilter`).
struct InitialSourceFilter<N: MeasurementNoiseEstimator> {
    var noiseEstimator: N
    var initOffset = AveragingBuffer()
    var lastMeasurement: InternalMeasurement<N.MeasurementDelay>?
    var samples: Int = 0

    private func currentAverage() -> Double {
        guard samples > 0 else { return 0 }
        return initOffset.data.prefix(samples).reduce(0, +) / Double(samples)
    }

    mutating func correctPeriod(_ period: Double?) {
        guard samples > 0, let period else { return }
        while currentAverage() > period / 2.0 {
            for i in initOffset.data.indices { initOffset.data[i] -= period }
        }
        while currentAverage() < -period / 2.0 {
            for i in initOffset.data.indices { initOffset.data[i] += period }
        }
    }

    mutating func update(_ measurement: InternalMeasurement<N.MeasurementDelay>, period: Double?) {
        var offset = measurement.offset.toSeconds()
        if let period {
            while offset - currentAverage() > period / 2.0 { offset -= period }
            while offset - currentAverage() < -period / 2.0 { offset += period }
        }
        noiseEstimator.update(measurement.delay)
        initOffset.update(offset)
        samples += 1
        lastMeasurement = measurement
        correctPeriod(period)
    }

    mutating func processOffsetSteering(_ steer: Double, period: Double?) {
        for i in initOffset.data.indices { initOffset.data[i] -= steer }
        correctPeriod(period)
    }
}

/// Fully-initialized per-source Kalman filter, plus the adaptive
/// poll-interval and wander (process-noise) estimation that rides on top
/// of it.
struct SourceFilter<N: MeasurementNoiseEstimator> {
    var state: KalmanState
    var clockWander: Double

    var noiseEstimator: N

    var precisionScore: Int = 0
    var pollScore: Int = 0
    var desiredPollInterval: PollInterval

    var lastMeasurement: InternalMeasurement<N.MeasurementDelay>
    var prevWasOutlier: Bool = false

    /// Last time a measurement was actually processed.
    var lastIter: Timestamp64

    mutating func progressFilterTime(_ time: Timestamp64, period: Double?) {
        state = state.progressTime(to: time, wander: clockWander, period: period)
    }

    /// Absorbs one measurement into the filter. Returns
    /// `(observeProbability, weight, measurementPeriod)`.
    mutating func absorbMeasurement(
        _ measurement: InternalMeasurement<N.MeasurementDelay>,
        period: Double?
    ) -> (Double, Double, Double) {
        let mDeltaT = (measurement.localtime - lastMeasurement.localtime).toSeconds()

        let measurementVec = Vector<1>([measurement.offset.toSeconds()])
        let measurementTransform = Matrix<1, 2>([[1, 0]])
        let measurementNoise = Matrix<1, 1>([[noiseEstimator.noiseEstimate()]])

        let (newState, stats) = state.absorbing(
            measurement: measurementTransform,
            value: measurementVec,
            noise: measurementNoise,
            period: period,
            periodCorrection: { value, prediction, period in
                guard let period else { return value }
                var value = value
                while (value - prediction).entry(0) > period / 2.0 {
                    value = value - Vector<1>([period])
                }
                while (value - prediction).entry(0) < -period / 2.0 {
                    value = value + Vector<1>([period])
                }
                return value
            }
        )

        state = newState
        lastMeasurement = measurement

        return (stats.observeProbability, stats.weight, mDeltaT)
    }

    /// Widens or narrows the poll interval to keep each measurement
    /// contributing a moderate (neither negligible nor overwhelming)
    /// amount of new information.
    mutating func updateDesiredPoll(
        sourceConfig: SourceConfig,
        KalmanConfig: KalmanConfig,
        p: Double,
        weight: Double,
        measurementPeriod: Double
    ) {
        let referenceMeasurementPeriod = desiredPollInterval.asDuration().toSeconds()
        if weight < KalmanConfig.pollIntervalLowWeight
            && measurementPeriod / referenceMeasurementPeriod > 0.75
        {
            pollScore -= 1
        } else if weight > KalmanConfig.pollIntervalHighWeight
            && measurementPeriod / referenceMeasurementPeriod < 1.4
        {
            pollScore += 1
        } else {
            pollScore -= pollScore.signum()
        }

        if p <= KalmanConfig.pollIntervalStepThreshold {
            desiredPollInterval = sourceConfig.pollIntervalLimits.min
            pollScore = 0
        } else if pollScore <= -KalmanConfig.pollIntervalHysteresis {
            desiredPollInterval = desiredPollInterval.inc(sourceConfig.pollIntervalLimits)
            pollScore = 0
        } else if pollScore >= KalmanConfig.pollIntervalHysteresis {
            desiredPollInterval = desiredPollInterval.dec(sourceConfig.pollIntervalLimits)
            pollScore = 0
        }
    }

    /// Correlates predicted vs. observed measurement error to adapt the
    /// clock-wander (process noise) estimate.
    mutating func updateWanderEstimate(KalmanConfig: KalmanConfig, p: Double, weight: Double) {
        if 1 - p < KalmanConfig.precisionLowProbability
            && weight > KalmanConfig.precisionMinimumWeight
        {
            precisionScore -= 1
        } else if 1 - p > KalmanConfig.precisionHighProbability {
            precisionScore += 1
        } else {
            precisionScore -= precisionScore.signum()
        }

        if precisionScore <= -KalmanConfig.precisionHysteresis {
            clockWander /= 4.0
            precisionScore = 0
        } else if precisionScore >= KalmanConfig.precisionHysteresis {
            clockWander *= 4.0
            precisionScore = 0
        }
    }

    /// Full per-measurement update: outlier rejection, time progression,
    /// measurement absorption, and wander/poll-interval adaptation.
    /// Returns `false` if the measurement was rejected or ignored.
    mutating func update(
        sourceConfig: SourceConfig,
        KalmanConfig: KalmanConfig,
        measurement: InternalMeasurement<N.MeasurementDelay>,
        period: Double?
    ) -> Bool {
        lastMeasurement.rootDelay = measurement.rootDelay
        lastMeasurement.rootDispersion = measurement.rootDispersion
        lastMeasurement.leap = measurement.leap

        if measurement.localtime < state.time {
            return false
        }

        lastIter = measurement.localtime

        if !prevWasOutlier
            && noiseEstimator.isOutlier(
                measurement.delay,
                threshold: KalmanConfig.delayOutlierThreshold
            )
        {
            prevWasOutlier = true
            return false
        }
        prevWasOutlier = false

        progressFilterTime(measurement.localtime, period: period)
        noiseEstimator.update(measurement.delay)

        let (p, weight, measurementPeriod) = absorbMeasurement(measurement, period: period)

        updateWanderEstimate(KalmanConfig: KalmanConfig, p: p, weight: weight)
        updateDesiredPoll(
            sourceConfig: sourceConfig,
            KalmanConfig: KalmanConfig,
            p: p,
            weight: weight,
            measurementPeriod: measurementPeriod
        )

        return true
    }

    mutating func processOffsetSteering(_ steer: Double, period: Double?) {
        state = state.processingOffsetSteering(steer, period: period)
        lastMeasurement.offset -= NTPDuration(seconds: steer)
        lastMeasurement.localtime += NTPDuration(seconds: steer)
    }

    mutating func processFrequencySteering(time: Timestamp64, steer: Double, period: Double?) {
        state = state.processFrequencySteering(
            to: time,
            steer: steer,
            wander: clockWander,
            period: period
        )
        lastMeasurement.offset += NTPDuration(
            seconds: steer * (time - lastMeasurement.localtime).toSeconds()
        )
    }
}

/// A source is either still in its initial averaging phase or running the
/// full Kalman filter. Swift's `enum` with associated values plays the
/// role of Rust's `SourceStateInner` enum directly — no extra indirection
/// needed the way Rust's `SourceState(SourceStateInner<D, N>)` newtype
/// wrapper provides (that wrapper exists in Rust mainly to control field
/// visibility, which Swift's `access control` handles per-declaration).
enum SourceState<N: MeasurementNoiseEstimator> {
    case initial(InitialSourceFilter<N>)
    case stable(SourceFilter<N>)

    static func starting(with noiseEstimator: N) -> SourceState {
        .initial(InitialSourceFilter(noiseEstimator: noiseEstimator))
    }

    /// Minimum delay floor (2^-18s in Rust); not load-bearing for the
    /// algorithm's math, reproduced for parity.
    static var minDelay: NTPDuration { NTPDuration(seconds: pow(2.0, -18)) }

    /// Feeds a measurement into whichever phase the source is in. Returns
    /// whether the clock steering logic should re-examine the situation.
    mutating func updateSelf(
        sourceConfig: SourceConfig,
        KalmanConfig: KalmanConfig,
        measurement rawMeasurement: InternalMeasurement<N.MeasurementDelay>,
        period: Double?
    ) -> Bool {
        var measurement = rawMeasurement
        let noiseEstimator: N
        switch self {
        case .initial(let filter): noiseEstimator = filter.noiseEstimator
        case .stable(let filter): noiseEstimator = filter.noiseEstimator
        }
        measurement.delay = noiseEstimator.preprocess(measurement.delay)

        switch self {
        case .initial(var filter):
            filter.update(measurement, period: period)
            if filter.samples == 8 {
                let newState = KalmanState(
                    state: Vector<2>([filter.initOffset.mean(), 0.0]),
                    uncertainty: Matrix<2, 2>([
                        [filter.initOffset.variance(), 0.0],
                        [0.0, sqr(KalmanConfig.initialFrequencyUncertainty)],
                    ]),
                    time: measurement.localtime
                ).correctPeriodicity(period)

                self = .stable(
                    SourceFilter(
                        state: newState,
                        clockWander: sqr(KalmanConfig.initialWander),
                        noiseEstimator: filter.noiseEstimator,
                        desiredPollInterval: sourceConfig.initialPollInterval,
                        lastMeasurement: measurement,
                        lastIter: measurement.localtime
                    )
                )
            } else {
                self = .initial(filter)
            }
            return true

        case .stable(var filter):
            let updated = filter.update(
                sourceConfig: sourceConfig,
                KalmanConfig: KalmanConfig,
                measurement: measurement,
                period: period
            )
            self = .stable(filter)
            return updated
        }
    }

    func snapshot(index: ClockId, config: KalmanConfig, period: Double?) -> SourceSnapshot? {
        switch self {
        case .initial(let filter):
            guard filter.samples > 0, let last = filter.lastMeasurement else { return nil }
            guard let maxRoundtrip = filter.noiseEstimator.maxRoundtrip(samples: filter.samples) else {
                return nil
            }
            return SourceSnapshot(
                index: index,
                state: KalmanState(
                    state: Vector<2>([
                        filter.initOffset.data.prefix(filter.samples).reduce(0, +) / Double(filter.samples),
                        0.0,
                    ]),
                    uncertainty: Matrix<2, 2>([[maxRoundtrip, 0.0], [0.0, initializationFreqUncertainty]]),
                    time: last.localtime
                ),
                wander: config.initialWander,
                delay: maxRoundtrip,
                period: period,
                sourceUncertainty: last.rootDispersion,
                sourceDelay: last.rootDelay,
                leapIndicator: last.leap,
                lastUpdate: last.localtime
            )
        case .stable(let filter):
            return SourceSnapshot(
                index: index,
                state: filter.state,
                wander: filter.clockWander,
                delay: filter.noiseEstimator.delayMean(),
                period: period,
                sourceUncertainty: filter.lastMeasurement.rootDispersion,
                sourceDelay: filter.lastMeasurement.rootDelay,
                leapIndicator: filter.lastMeasurement.leap,
                lastUpdate: filter.lastIter
            )
        }
    }

    func desiredPoll(limits: PollIntervalLimits) -> PollInterval {
        switch self {
        case .initial: return limits.min
        case .stable(let filter): return filter.desiredPollInterval
        }
    }

    mutating func processOffsetSteering(_ steer: Double, period: Double?) {
        var steer = steer
        if let period { steer = steer.truncatingRemainder(dividingBy: period) }
        switch self {
        case .initial(var filter):
            filter.processOffsetSteering(steer, period: period)
            self = .initial(filter)
        case .stable(var filter):
            filter.processOffsetSteering(steer, period: period)
            self = .stable(filter)
        }
    }

    mutating func processFrequencySteering(time: Timestamp64, steer: Double, period: Double?) {
        guard case .stable(var filter) = self else { return }
        filter.processFrequencySteering(time: time, steer: steer, period: period)
        self = .stable(filter)
    }
}

// Convenience initializer matching Rust's field defaults for a freshly
// promoted `SourceFilter` (precisionScore/pollScore/prevWasOutlier all
// start at their zero values, which Swift's stored-property defaults
// above already provide).
extension SourceFilter {
    init(
        state: KalmanState,
        clockWander: Double,
        noiseEstimator: N,
        desiredPollInterval: PollInterval,
        lastMeasurement: InternalMeasurement<N.MeasurementDelay>,
        lastIter: Timestamp64
    ) {
        self.state = state
        self.clockWander = clockWander
        self.noiseEstimator = noiseEstimator
        self.desiredPollInterval = desiredPollInterval
        self.lastMeasurement = lastMeasurement
        self.lastIter = lastIter
    }
}

extension InitialSourceFilter {
    init(noiseEstimator: N) {
        self.noiseEstimator = noiseEstimator
    }
}

/// Swift analogue of Rust's `InternalSourceController` trait: the surface a
/// clock controller uses to talk to one source's filter.
protocol InternalSourceController {
    associatedtype ControllerMessage
    associatedtype SourceMessage
    associatedtype MeasurementDelay

    mutating func handle(message: ControllerMessage)
    mutating func handle(measurement: InternalMeasurement<MeasurementDelay>) -> SourceMessage?
    func desiredPollInterval() -> PollInterval
    func observe() -> ObservableSourceTimedata
}

/// Per-source controller wrapping a `SourceState`, generic over the noise
/// estimator the way Rust's `KalmanSourceController<D, N>` is. Two
/// convenience aliases below mirror `TwoWayKalmanSourceController` /
/// `OneWayKalmanSourceController`.
struct KalmanSourceController<N: MeasurementNoiseEstimator> {
    let index: ClockId
    var state: SourceState<N>
    let period: Double?
    let KalmanConfig: KalmanConfig
    let sourceConfig: SourceConfig

    public init(
        index: ClockId,
        KalmanConfig: KalmanConfig,
        period: Double?,
        sourceConfig: SourceConfig,
        noiseEstimator: N
    ) {
        self.index = index
        self.state = .starting(with: noiseEstimator)
        self.period = period
        self.KalmanConfig = KalmanConfig
        self.sourceConfig = sourceConfig
    }
}

typealias TwoWayKalmanSourceController = KalmanSourceController<AveragingBuffer>
typealias OneWayKalmanSourceController = KalmanSourceController<FixedMeasurementNoise>

extension KalmanSourceController: InternalSourceController {
    public typealias ControllerMessage = KalmanControllerMessage
    public typealias SourceMessage = KalmanSourceMessage
    public typealias MeasurementDelay = N.MeasurementDelay

    public mutating func handle(message: KalmanControllerMessage) {
        switch message {
        case .step(let steer):
            state.processOffsetSteering(steer, period: period)
        case .freqChange(let steer, let time):
            state.processFrequencySteering(time: time, steer: steer, period: period)
        }
    }

    public mutating func handle(
        measurement: InternalMeasurement<N.MeasurementDelay>
    )
        -> KalmanSourceMessage?
    {
        guard
            state.updateSelf(
                sourceConfig: sourceConfig,
                KalmanConfig: KalmanConfig,
                measurement: measurement,
                period: period
            )
        else { return nil }

        return state.snapshot(index: index, config: KalmanConfig, period: period)
            .map(KalmanSourceMessage.init)
    }

    func desiredPollInterval() -> PollInterval {
        state.desiredPoll(limits: sourceConfig.pollIntervalLimits)
    }

    public func observe() -> ObservableSourceTimedata {
        state.snapshot(index: index, config: KalmanConfig, period: period)?.observe()
            ?? ObservableSourceTimedata(
                offset: .zero,
                uncertainty: .max,
                delay: .max,
                remoteDelay: .max,
                remoteUncertainty: .max,
                lastUpdate: Timestamp64(0)
            )
    }
}
