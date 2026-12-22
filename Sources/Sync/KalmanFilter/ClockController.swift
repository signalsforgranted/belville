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

import Logging
import NTP

public enum KalmanControllerMessage: Sendable {
    case step(steer: Double)
    case freqChange(steer: Double, time: Timestamp64)
}

/// A source's filter snapshot, as sent to the clock controller after absorbing a measurement.
public struct KalmanSourceMessage: Sendable {
    public var inner: SourceSnapshot
    public init(_ inner: SourceSnapshot) { self.inner = inner }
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

/// Combines measurements from every source and steers the clock.
///
/// A single controller is shared by every `NTPSynchroniser` in a client. Each source registers
/// and feeds measurements back through the returned controller; this shared instance then decides
/// what the consensus time is and if the clock must be adjusted towards it.
public actor KalmanClockController<C: NTPClock> {
    var sources: [ClockId: (snapshot: SourceSnapshot?, usable: Bool)] = [:]

    /// Steers each source's own filter
    var pendingSteers: [ClockId: [KalmanControllerMessage]] = [:]

    /// Sources never advertised as the system peer, doing so implies stratum 1.
    var periodicSources: Set<ClockId> = []
    let clock: C
    private let synchronisationConfig: SynchronisationConfig
    private let kalmanConfig: KalmanConfig
    private var freqOffset: Double = 0
    var timedata = TimeSnapshot()
    private var desiredFreq: Double = 0
    var inStartup = true

    /// When consensus was last reached, so prolonged loss can be measured and reported, or `nil` if
    /// it has not yet happened.
    public var lastConsensus: Timestamp64?

    /// Whether the loss has been reported already, so it's not alerted on every single update.
    private var lossReported = false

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

    /// Take over discipline of the clock.
    ///
    /// Disables the kernel's own NTP algorithm so the two don't attempt to steer the same clock.
    /// This should only be called once before any source is added.
    public func takeControl() throws {
        try clock.disableNtpAlgorithm()
        try clock.statusUpdate(.unknown)
    }

    /// Register a source and get the per-source filter to feed measurements into.
    /// - Parameters:
    ///   - id: Identifier for this source
    ///   - sourceConfig: Polling configuration to apply to this source
    /// - Returns: The per-source controller that measurements are handed to
    public func addSource(_ id: ClockId, sourceConfig: SourceConfig) -> TwoWayKalmanSourceController {
        registerSource(id)
        return KalmanSourceController(
            index: id,
            KalmanConfig: kalmanConfig,
            period: nil,
            sourceConfig: sourceConfig,
            noiseEstimator: AveragingBuffer()
        )
    }

    /// Register a fixed periodic source
    ///
    /// - Parameters:
    ///   - id: Identifier for the source
    ///   - sourceConfig: Polling configuration to apply to this source
    ///   - noise: The fixed noised estimate
    /// - Returns: The per-source controller that measurements are handed to
    public func addPeriodicSource(
        _ id: ClockId,
        sourceConfig: SourceConfig,
        noise: FixedMeasurementNoise
    ) -> OneWayKalmanSourceController {
        periodicSources.insert(id)
        registerSource(id)
        return OneWayKalmanSourceController(
            index: id,
            KalmanConfig: kalmanConfig,
            period: 1.0,
            sourceConfig: sourceConfig,
            noiseEstimator: noise
        )
    }

    /// Register the source to the pending steers, regardless of kind.
    private func registerSource(_ id: ClockId) {
        sources[id] = (nil, false)
        pendingSteers[id] = []
    }

    /// Remove a source.
    ///
    /// - Parameter id: The clock identifier
    public func removeSource(_ id: ClockId) -> Int {
        periodicSources.remove(id)
        sources.removeValue(forKey: id)
        pendingSteers.removeValue(forKey: id)
        if timedata.systemPeer == id {
            timedata.systemPeer = nil
            timedata.stratum = nil
        }
        return sources.keys.filter { !periodicSources.contains($0) }.count
    }

    /// Record a steer that every source's filter must account for
    private func enqueueSteer(_ message: KalmanControllerMessage) {
        for id in sources.keys { pendingSteers[id, default: []].append(message) }
    }

    /// Take, and clear the steers this source has not yet applied.
    ///
    /// - Parameter id: The clock identifier
    /// - Returns: Outstanding controller messages
    public func takePendingSteers(_ id: ClockId) -> [KalmanControllerMessage] {
        defer { pendingSteers[id] = [] }
        return pendingSteers[id] ?? []
    }

    /// Update a given source's usability
    ///
    /// - Parameters:
    ///   - id: The clock identifier
    ///   - usable: State of source
    public func sourceUpdate(_ id: ClockId, usable: Bool) {
        sources[id]?.usable = usable
    }

    /// The current consensus view of the clock.
    ///
    /// This is what a server reports to its own clients as its root delay, dispersion, and leap
    /// seconds.
    /// - Returns: Snapshot of current time state
    public func currentSnapshot() -> TimeSnapshot { self.timedata }

    /// If the clock is disciplined closely enough for a source to identify the specific second the
    /// pulses mark.
    ///
    /// - Parameters:
    ///   - bound: Largest root dispersion when the second is obvious
    ///   - time: Time to evaluate the dispersion at
    /// - Returns: `true` when consensus has been reached and hasn't decayed beyond the boundary
    public func isDisciplined(within bound: NTPDuration, at time: Timestamp64) -> Bool {
        guard lastConsensus != nil else { return false }
        return timedata.rootDispersion(at: time) < bound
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
        return try updateClock(measurementTime: time)
    }

    /// Non-measurement-driven update
    ///
    /// This is invoked when a previously scheduled `nextUpdate` deadline fires (e.g. to end a
    /// slew).
    /// - Returns: The resulting updated internal state
    public func timeUpdate() throws -> InternalStateUpdate {
        try changeDesiredFrequency(newFreq: 0, freqDelta: 0)
    }

    // MARK: - Core steering algorithm

    private func updateClock(measurementTime: Timestamp64) throws -> InternalStateUpdate {
        // A given source's filter can't go backwards, so combine at the latest time instead of
        // discarding the measurement.
        let time = sources.values
            .compactMap { $0.snapshot?.state.time }
            .reduce(measurementTime) { Swift.max($0, $1) }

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
            if let lastConsensus {
                let elapsed = (time - lastConsensus).toSeconds()
                KalmanMetrics.secondsSinceConsensus.record(elapsed)
                if !lossReported, elapsed > synchronisationConfig.consensusLossWarning.toSeconds() {
                    logger.warning("No consensus for \(elapsed) seconds - system clock is no longer being disciplined")
                    // Notify the kernel that the clock is now in an unsynchronised state, so that
                    // anything reading it (like say, an NTP server) can notify downstream. This can
                    // be updated upon the next succesful combine.
                    try clock.setSynchronised(false)
                    lossReported = true
                }
            }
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

        // Before we start making any changes to the system clock, disable the NTP algorithm
        // so no other processes can clash with our adjustments.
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
            // offsetDelta is likely an extreme estimate right at the threshold crossing, so only
            // partially correct it here to avoid overcorrecting; freqDelta doesn't have that issue
            // once slewing starts, so it's corrected in full.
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
        timedata.systemPeer = systemPeer(
            current: timedata.systemPeer,
            used: combined.sources,
            excluded: periodicSources
        )

        timedata.stratum = timedata.systemPeer
            .flatMap { sources[$0]?.snapshot?.stratum }
            .map { stratum(below: $0) }

        timedata.rootVarianceBaseTime = time
        timedata.rootVarianceBase = combined.estimate.uncertainty.entry(0, 0)
        timedata.rootVarianceLinear = combined.estimate.uncertainty.entry(0, 1)
        timedata.rootVarianceQuadratic = combined.estimate.uncertainty.entry(1, 1)
        timedata.rootVarianceCubic = selection.map(\.wander).max() ?? kalmanConfig.initialWander

        try clock.errorEstimateUpdate(
            estimatedError: timedata.rootDispersion(at: time),
            maximumError: timedata.rootDelay
        )

        // A combined estimate means sources are agreed and the clock is being steered, so we can
        // now set the clock as being synchronised which was unset by `disableNtpAlgorithm()`.
        try clock.setSynchronised(true)

        if let leap = combined.leapIndicator {
            try clock.statusUpdate(leap)
            timedata.leapIndicator = leap
        }

        if lossReported, let lastConsensus {
            logger.info("Consensus restored after \((time - lastConsensus).toSeconds()) seconds")
            lossReported = false
        }
        lastConsensus = time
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
            enqueueSteer(.step(steer: change))
            return InternalStateUpdate(sourceMessage: .step(steer: change))
        } else {
            // Start (or continue) a slew towards the target offset, unless change is zero, in which
            // case we just end it here to prevent divide-by-zero further along.
            guard change != 0 else {
                logger.debug("Update is zero, not slewing the clock")
                return InternalStateUpdate()
            }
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
            logger.warning("Frequency changed by \(change * 1e6)ppm. This might cause issues with other software.")
        } else {
            logger.info("Frequency changed by \(change * 1e6)ppm")
        }
        enqueueSteer(.freqChange(steer: actualChange, time: freqUpdateTime))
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
