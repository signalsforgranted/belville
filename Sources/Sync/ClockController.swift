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

import Logging
import NTP

public enum KalmanControllerMessage: Sendable {
    case step(steer: Double)
    case freqChange(steer: Double, time: Timestamp64)
}

/// A source's filter snapshot, as sent to the clock controller after
/// absorbing a measurement.
public struct KalmanSourceMessage: Sendable {
    public var inner: SourceSnapshot
    public init(_ inner: SourceSnapshot) { self.inner = inner }
}

public struct SourceConfig: Sendable {
    public var pollIntervalLimits: PollIntervalLimits = .default
    public var initialPollInterval: PollInterval = PollIntervalLimits.default.min
    public init() {}
    public static let `default` = SourceConfig()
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

/// Minimal system-clock interface the controller steers.
///
/// This is to allow for several implementations to aid in testing.
public protocol NTPClock {
    func now() throws -> Timestamp64
    func setFrequency(_ freq: Double) throws -> Timestamp64
    func getFrequency() throws -> Double
    func stepClock(_ offset: NTPDuration) throws -> Timestamp64
    func disableNtpAlgorithm() throws
    func errorEstimateUpdate(estimatedError: NTPDuration, maximumError: NTPDuration) throws
    func statusUpdate(_ leap: LeapIndicator) throws
}

/// Return value of a clock-controller step: what (if anything) changed.
public struct InternalStateUpdate: Sendable {
    public var sourceMessage: KalmanControllerMessage?
    public var timeSnapshot: TimeSnapshot?
    public var usedSources: [ClockId]?
    public var nextUpdate: TimeInterval?

    public init(
        sourceMessage: KalmanControllerMessage? = nil,
        timeSnapshot: TimeSnapshot? = nil,
        usedSources: [ClockId]? = nil,
        nextUpdate: TimeInterval? = nil
    ) {
        self.sourceMessage = sourceMessage
        self.timeSnapshot = timeSnapshot
        self.usedSources = usedSources
        self.nextUpdate = nextUpdate
    }
}

public enum KalmanControllerError: Error {
    case clockStepThresholdExceeded
    case clockOperationFailed(Error)
}

public actor KalmanClockController<C: NTPClock> {
    var sources: [ClockId: (snapshot: SourceSnapshot?, usable: Bool)] = [:]
    let clock: C
    private let synchronisationConfig: SynchronisationConfig
    private let kalmanConfig: KalmanConfig
    private var freqOffset: Double = 0
    var timedata = TimeSnapshot()
    private var desiredFreq: Double = 0
    var inStartup = true

    private let logger: Logger

    public init(
        clock: C,
        synchronisationConfig: SynchronisationConfig,
        kalmanConfig: KalmanConfig,
        logger: Logger = Logger(label: "kalman-filter.controller")
    ) throws {
        self.clock = clock
        self.synchronisationConfig = synchronisationConfig
        self.kalmanConfig = kalmanConfig
        self.freqOffset = try clock.getFrequency()
        self.timedata.accumulatedStepsThreshold = synchronisationConfig.accumulatedStepPanicThreshold
        self.logger = logger
    }

    public func takeControl() throws {
        try clock.disableNtpAlgorithm()
        try clock.statusUpdate(.unknown)
    }

    public func addSource(_ id: ClockId, sourceConfig: SourceConfig) -> TwoWayKalmanSourceController {
        sources[id] = (nil, false)
        return KalmanSourceController(
            index: id,
            KalmanConfig: kalmanConfig,
            period: nil,
            sourceConfig: sourceConfig,
            noiseEstimator: AveragingBuffer()
        )
    }

    public func removeSource(_ id: ClockId) {
        sources.removeValue(forKey: id)
    }

    public func sourceUpdate(_ id: ClockId, usable: Bool) {
        sources[id]?.usable = usable
    }

    // MARK: - Test support

    func setInStartupForTest(_ value: Bool) {
        inStartup = value
    }

    func setSourceForTest(_ id: ClockId, snapshot: SourceSnapshot?, usable: Bool) {
        sources[id] = (snapshot, usable)
    }

    /// Called when a source reports a new filtered snapshot.
    public func sourceMessage(
        _ id: ClockId,
        message: KalmanSourceMessage
    ) throws
        -> InternalStateUpdate
    {
        guard sources[id] != nil else {
            logger.error("Internal error: update from non-existent source \(id)!")
            return InternalStateUpdate()
        }
        let time = message.inner.lastUpdate
        sources[id]?.snapshot = message.inner
        return try updateClock(time: time)
    }

    /// Non-measurement-driven update, invoked when a previously scheduled
    /// `nextUpdate` deadline fires (e.g. to end a slew).
    public func timeUpdate() throws -> InternalStateUpdate {
        try changeDesiredFrequency(newFreq: 0, freqDelta: 0)
    }

    // MARK: - Core steering algorithm (kalman/mod.rs's `update_clock` et al.)

    private func updateClock(time: Timestamp64) throws -> InternalStateUpdate {
        // Don't move backward relative to any source's own filter time.
        let anySourceAhead = sources.values.contains { entry in
            guard let sourceTime = entry.snapshot?.state.time else { return false }
            return (time - sourceTime) < .zero
        }
        if anySourceAhead {
            return InternalStateUpdate(timeSnapshot: timedata)
        }

        for id in Array(sources.keys) {
            guard var snapshot = sources[id]?.snapshot else { continue }
            snapshot.state = snapshot.state.progressTime(
                to: time,
                wander: snapshot.wander,
                period: snapshot.period
            )
            sources[id]?.snapshot = snapshot
        }

        let candidates = sources.values.compactMap { $0.usable ? $0.snapshot : nil }
        let selection = SourceSelector.select(
            syncConfig: synchronisationConfig,
            kalmanConfig: kalmanConfig,
            sources: candidates
        )
        KalmanMetrics.selectionCandidates.record(candidates.count)
        KalmanMetrics.selectionSelected.record(selection.count)

        guard let combined = combine(selection: selection, config: kalmanConfig) else {
            logger.info("No consensus on current time")
            KalmanMetrics.combineQuorumFailures.increment()
            return InternalStateUpdate(timeSnapshot: timedata)
        }

        logger.debug(
            """
            Offset: \(combined.estimate.offset * 1e3)±\
            \(combined.estimate.offsetVariance.squareRoot() * 1e3)ms, \
            frequency: \(combined.estimate.frequency * 1e6)±\
            \(combined.estimate.frequencyVariance.squareRoot() * 1e6)ppm
            """
        )

        if inStartup {
            try clock.disableNtpAlgorithm()
        }

        let freqDelta = combined.estimate.frequency - desiredFreq
        let freqUncertainty = combined.estimate.frequencyVariance.squareRoot()
        let offsetDelta = combined.estimate.offset
        let offsetUncertainty = combined.estimate.offsetVariance.squareRoot()

        let nextUpdate: InternalStateUpdate
        if desiredFreq == 0
            && Swift.abs(offsetDelta) > offsetUncertainty * kalmanConfig.steerOffsetThreshold
        {
            // offsetDelta is likely an extreme estimate right at the
            // threshold crossing, so only partially correct it here to
            // avoid overcorrecting; freqDelta doesn't have that issue once
            // slewing starts, so it's corrected in full.
            nextUpdate = try steerOffset(
                change: offsetDelta - offsetUncertainty
                    * kalmanConfig.steerOffsetLeftover * offsetDelta.signum,
                freqDelta: freqDelta
            )
        } else if Swift.abs(freqDelta) > freqUncertainty * kalmanConfig.steerFrequencyThreshold {
            nextUpdate = try steerFrequency(
                change: freqDelta - freqUncertainty
                    * kalmanConfig.steerFrequencyLeftover * freqDelta.signum
            )
        } else {
            nextUpdate = InternalStateUpdate()
        }

        timedata.rootDelay = combined.delay
        timedata.rootVarianceBaseTime = time
        timedata.rootVarianceBase = combined.estimate.uncertainty.entry(0, 0)
        timedata.rootVarianceLinear = combined.estimate.uncertainty.entry(0, 1)
        timedata.rootVarianceQuadratic = combined.estimate.uncertainty.entry(1, 1)
        timedata.rootVarianceCubic = selection.map(\.wander).max() ?? kalmanConfig.initialWander

        try clock.errorEstimateUpdate(
            estimatedError: timedata.rootDispersion(at: time),
            maximumError: timedata.rootDelay
        )

        if let leap = combined.leapIndicator {
            try clock.statusUpdate(leap)
            timedata.leapIndicator = leap
        }

        inStartup = false

        return InternalStateUpdate(
            sourceMessage: nextUpdate.sourceMessage,
            timeSnapshot: timedata,
            usedSources: combined.sources,
            nextUpdate: nextUpdate.nextUpdate
        )
    }

    private func checkOffsetSteer(change: Double) throws {
        let change = NTPDuration(seconds: change)
        if inStartup {
            guard synchronisationConfig.startupStepPanicThreshold.isWithin(change) else {
                logger.error(
                    "Unusually large clock step during startup phase, please verify clock and reference clock state!"
                )
                KalmanMetrics.clockStepThresholdExceeded.increment()
                throw KalmanControllerError.clockStepThresholdExceeded
            }
        } else {
            timedata.accumulatedSteps += change.abs()
            let withinSingleStep = synchronisationConfig.singleStepPanicThreshold.isWithin(change)
            let withinAccumulated =
                synchronisationConfig.accumulatedStepPanicThreshold
                .map { timedata.accumulatedSteps <= $0 } ?? true
            guard withinSingleStep, withinAccumulated else {
                logger.error("Unusually large clock step, please verify clock and reference clock state!")
                KalmanMetrics.clockStepThresholdExceeded.increment()
                throw KalmanControllerError.clockStepThresholdExceeded
            }
        }
    }

    func steerOffset(change: Double, freqDelta: Double) throws -> InternalStateUpdate {
        if Swift.abs(change) > kalmanConfig.stepThreshold {
            // Step the clock instantaneously.
            try checkOffsetSteer(change: change)
            KalmanMetrics.clockSteps.increment()
            KalmanMetrics.clockStepSize.record(Swift.abs(change))
            _ = try clock.stepClock(NTPDuration(seconds: change))
            for id in Array(sources.keys) {
                guard var snapshot = sources[id]?.snapshot else { continue }
                snapshot.state = snapshot.state.processOffsetSteering(change, period: snapshot.period)
                sources[id]?.snapshot = snapshot
            }
            return InternalStateUpdate(sourceMessage: .step(steer: change))
        } else {
            // Start (or continue) a slew towards the target offset.
            let freq = Swift.min(
                kalmanConfig.slewMaximumFrequencyOffset,
                Swift.abs(change) / kalmanConfig.slewMinimumDuration
            )
            let duration = Swift.abs(change) / freq
            let update = try changeDesiredFrequency(newFreq: -freq * change.signum, freqDelta: freqDelta)
            return InternalStateUpdate(
                sourceMessage: update.sourceMessage,
                timeSnapshot: update.timeSnapshot,
                usedSources: update.usedSources,
                nextUpdate: duration
            )
        }
    }

    private func changeDesiredFrequency(
        newFreq: Double,
        freqDelta: Double
    ) throws
        -> InternalStateUpdate
    {
        let change = desiredFreq - newFreq + freqDelta
        desiredFreq = newFreq
        return try steerFrequency(change: change)
    }

    func steerFrequency(change: Double) throws -> InternalStateUpdate {
        let newFreqOffset = (((1 + freqOffset) * (1 + change)) - 1)
            .clamped(to: -kalmanConfig.maximumFrequencySteer...kalmanConfig.maximumFrequencySteer)
        let actualChange = (1 + newFreqOffset) / (1 + freqOffset) - 1
        freqOffset = newFreqOffset
        KalmanMetrics.clockSlews.increment()
        KalmanMetrics.clockFreqOffset.record(freqOffset)

        let freqUpdateTime = try clock.setFrequency(freqOffset)
        for id in Array(sources.keys) {
            guard var snapshot = sources[id]?.snapshot else { continue }
            snapshot.state = snapshot.state.processFrequencySteering(
                to: freqUpdateTime,
                steer: actualChange,
                wander: snapshot.wander,
                period: snapshot.period
            )
            sources[id]?.snapshot = snapshot
        }
        if synchronisationConfig.warnOnJump {
            logger.warning("Jumped offset by \(change * 1e3)ms. This might cause issues with other software.")
        } else {
            logger.info("Jumped offset by \(change * 1e3)ms")
        }
        return InternalStateUpdate(
            sourceMessage: .freqChange(steer: actualChange, time: freqUpdateTime)
        )
    }
}

extension Double {
    fileprivate var signum: Double { self > 0 ? 1 : (self < 0 ? -1 : self) }

    fileprivate func clamped(to range: ClosedRange<Double>) -> Double {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}
