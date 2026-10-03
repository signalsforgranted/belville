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

import NTP
import Testing

@testable import Sync

struct KalmanSourceTests {
    private func measurement<D>(
        delay: D,
        offset: Double,
        localtime: Timestamp64
    )
        -> InternalMeasurement<D>
    {
        InternalMeasurement(
            delay: delay,
            offset: NTPDuration(seconds: offset),
            localtime: localtime,
            rootDelay: .zero,
            rootDispersion: .zero,
            leap: .normal,
            synchronised: true,
            precision: 0,
            stratum: 1
        )
    }

    private func averagingBuffer(_ data: [Double]) -> AveragingBuffer {
        var buffer = AveragingBuffer()
        buffer.data = data
        return buffer
    }

    // This runs synchronously, as not to mess with the system clock.
    private func offsetSteeringAndMeasurements<N: MeasurementNoiseEstimator>(
        noiseEstimator: N,
        delay: N.MeasurementDelay
    ) {
        let base: Timestamp64 = .zero

        var source1 = SourceState.stable(
            SourceFilter(
                state: KalmanState(
                    state: Vector<2>([20e-3, 0]),
                    uncertainty: Matrix<2, 2>([[1e-6, 0], [0, 1e-8]]),
                    time: base
                ),
                clockWander: 1e-8,
                noiseEstimator: noiseEstimator,
                desiredPollInterval: PollIntervalLimits.default.min,
                lastMeasurement: measurement(delay: delay, offset: 20e-3, localtime: base),
                lastIter: base
            )
        )
        source1.processOffsetSteering(20e-3, period: nil)
        #expect(
            abs(source1.snapshot(index: ClockId(0), config: KalmanConfig(), period: nil)!.state.offset)
                < 1e-7
        )

        var source2 = SourceState.stable(
            SourceFilter(
                state: KalmanState(
                    state: Vector<2>([20e-3, 0]),
                    uncertainty: Matrix<2, 2>([[1e-6, 0], [0, 1e-8]]),
                    time: base
                ),
                clockWander: 0.0,
                noiseEstimator: noiseEstimator,
                desiredPollInterval: PollIntervalLimits.default.min,
                lastMeasurement: measurement(delay: delay, offset: 20e-3, localtime: base),
                lastIter: base
            )
        )
        source2.processOffsetSteering(20e-3, period: nil)
        #expect(
            abs(source2.snapshot(index: ClockId(0), config: KalmanConfig(), period: nil)!.state.offset)
                < 1e-7
        )

        _ = source2.updateSelf(
            sourceConfig: SourceConfig(),
            KalmanConfig: KalmanConfig(),
            measurement: measurement(
                delay: delay,
                offset: 20e-3,
                localtime: base + NTPDuration(seconds: 1000.0)
            ),
            period: nil
        )
        #expect(
            abs(
                source2.snapshot(index: ClockId(0), config: KalmanConfig(), period: nil)!.state.offset
                    - 20e-3
            ) < 1e-7
        )
        #expect(
            abs(
                source2.snapshot(index: ClockId(0), config: KalmanConfig(), period: nil)!.state.frequency
                    - 20e-6
            ) < 1e-7
        )

        var source3 = SourceState.stable(
            SourceFilter(
                state: KalmanState(
                    state: Vector<2>([-20e-3, 0]),
                    uncertainty: Matrix<2, 2>([[1e-6, 0], [0, 1e-8]]),
                    time: base
                ),
                clockWander: 0.0,
                noiseEstimator: noiseEstimator,
                desiredPollInterval: PollIntervalLimits.default.min,
                lastMeasurement: measurement(delay: delay, offset: -20e-3, localtime: base),
                lastIter: base
            )
        )
        source3.processOffsetSteering(-20e-3, period: nil)
        #expect(
            abs(source3.snapshot(index: ClockId(0), config: KalmanConfig(), period: nil)!.state.offset)
                < 1e-7
        )

        _ = source3.updateSelf(
            sourceConfig: SourceConfig(),
            KalmanConfig: KalmanConfig(),
            measurement: measurement(
                delay: delay,
                offset: -20e-3,
                localtime: base + NTPDuration(seconds: 1000.0)
            ),
            period: nil
        )
        #expect(
            abs(
                source3.snapshot(index: ClockId(0), config: KalmanConfig(), period: nil)!.state.offset
                    - -20e-3
            ) < 1e-7
        )
        #expect(
            abs(
                source3.snapshot(index: ClockId(0), config: KalmanConfig(), period: nil)!.state.frequency
                    - -20e-6
            ) < 1e-7
        )
    }

    @Test("offset steering combined with later measurements (AveragingBuffer)")
    func offsetSteeringAndMeasurementsNormal() {
        offsetSteeringAndMeasurements(
            noiseEstimator: averagingBuffer([0, 0, 0, 0, 0.875e-6, 0.875e-6, 0.875e-6, 0.875e-6]),
            delay: .zero
        )
    }

    @Test("offset steering combined with later measurements (FixedMeasurementNoise)")
    func offsetSteeringAndMeasurementsConstantNoiseEstimate() {
        offsetSteeringAndMeasurements(
            noiseEstimator: FixedMeasurementNoise(precision: 1e-9, accuracy: 0.0),
            delay: ()
        )
    }

    @Test("offset steering wraps around the source's period")
    func offsetSteeringPeriodic() {
        let base: Timestamp64 = .zero
        var source = SourceState.stable(
            SourceFilter(
                state: KalmanState(
                    state: Vector<2>([0.4, 0]),
                    uncertainty: Matrix<2, 2>([[1e-6, 0], [0, 1e-8]]),
                    time: base
                ),
                clockWander: 1e-8,
                noiseEstimator: averagingBuffer([0, 0, 0, 0, 0.875e-6, 0.875e-6, 0.875e-6, 0.875e-6]),
                desiredPollInterval: PollIntervalLimits.default.min,
                lastMeasurement: measurement(
                    delay: NTPDuration(seconds: 0.0),
                    offset: 0.4,
                    localtime: base
                ),
                lastIter: base
            )
        )

        source.processOffsetSteering(-0.2, period: 1.0)
        #expect(
            source.snapshot(index: ClockId(0), config: KalmanConfig(), period: 1.0)!.offset + 0.4
                < 0.001
        )

        source.processOffsetSteering(100.5, period: 1.0)
        #expect(
            source.snapshot(index: ClockId(0), config: KalmanConfig(), period: 1.0)!.offset - 0.1
                < 0.001
        )
    }

    @Test("a periodic measurement is folded to the nearest wraparound before absorption")
    func periodicMeasurement() {
        let base: Timestamp64 = .zero
        let noiseBuffer = averagingBuffer([0, 0, 0, 0, 1e-6, 1e-6, 1e-6, 1e-6])

        var source = SourceState.stable(
            SourceFilter(
                state: KalmanState(
                    state: Vector<2>([0.4, 0]),
                    uncertainty: Matrix<2, 2>([[noiseBuffer.noiseEstimate(), 0], [0, 1e-8]]),
                    time: base
                ),
                clockWander: 1e-8,
                noiseEstimator: noiseBuffer,
                desiredPollInterval: PollIntervalLimits.default.min,
                lastMeasurement: measurement(
                    delay: NTPDuration(seconds: 0.0),
                    offset: 0.4,
                    localtime: base
                ),
                lastIter: base
            )
        )

        _ = source.updateSelf(
            sourceConfig: SourceConfig(),
            KalmanConfig: KalmanConfig(),
            measurement: measurement(delay: .zero, offset: -0.3, localtime: base),
            period: 1.0
        )

        #expect(
            source.snapshot(index: ClockId(0), config: KalmanConfig(), period: 1.0)!.offset + 0.45
                < 0.001
        )
    }

    @Test("periodic measurements fold correctly during initial-phase averaging")
    func periodicMeasurementInit() {
        let base: Timestamp64 = .zero
        var source = SourceState.starting(
            with: averagingBuffer([0, 0, 0, 0, 0.875e-6, 0.875e-6, 0.875e-6, 0.875e-6])
        )
        #expect(source.snapshot(index: ClockId(0), config: KalmanConfig(), period: nil) == nil)

        let steps: [(offset: Double, elapsed: Double, period: Double?)] = [
            (0.48, 1.0, 1.0), (0.49, 2.0, 1.0), (0.50, 3.0, 1.0),
            (-0.49, 4.0, 1.0), (-0.48, 5.0, 1.0), (-0.47, 6.0, 1.0), (-0.46, 7.0, 1.0),
            (-0.45, 8.0, nil),
        ]
        for step in steps {
            _ = source.updateSelf(
                sourceConfig: SourceConfig(),
                KalmanConfig: KalmanConfig(),
                measurement: measurement(
                    delay: .zero,
                    offset: step.offset,
                    localtime: base + NTPDuration(seconds: step.elapsed)
                ),
                period: step.period
            )
            #expect(
                abs(source.snapshot(index: ClockId(0), config: KalmanConfig(), period: 1.0)!.offset)
                    < 0.5001
            )
        }

        #expect(
            source.snapshot(index: ClockId(0), config: KalmanConfig(), period: 1.0)!.offsetUncertainty
                < 0.1
        )
    }

    @Test("frequency steering updates state and re-anchors the last measurement")
    func freqSteering() {
        let noiseEstimator = averagingBuffer([0, 0, 0, 0, 0.875e-6, 0.875e-6, 0.875e-6, 0.875e-6])
        let delay = NTPDuration(seconds: 0.0)
        let base: Timestamp64 = .zero

        var filter = SourceFilter(
            state: KalmanState(
                state: Vector<2>([0, 0]),
                uncertainty: Matrix<2, 2>([[1e-6, 0], [0, 1e-8]]),
                time: base
            ),
            clockWander: 1e-8,
            noiseEstimator: noiseEstimator,
            desiredPollInterval: PollIntervalLimits.default.min,
            lastMeasurement: measurement(delay: delay, offset: 0.0, localtime: base),
            lastIter: base
        )

        filter.processFrequencySteering(
            time: base + NTPDuration(seconds: 5.0),
            steer: 200e-6,
            period: nil
        )
        #expect(abs(filter.state.frequency - -200e-6) < 1e-10)
        #expect(abs(filter.state.offset) < 1e-8)
        #expect(abs(filter.lastMeasurement.offset.toSeconds() - 1e-3) < 1e-8)

        filter.processFrequencySteering(
            time: base + NTPDuration(seconds: 10.0),
            steer: -200e-6,
            period: nil
        )
        #expect(abs(filter.state.frequency) < 1e-10)
        #expect(abs(filter.state.offset - -1e-3) < 1e-8)
        #expect(abs(filter.lastMeasurement.offset.toSeconds() - -1e-3) < 1e-8)

        var source = SourceState.stable(
            SourceFilter(
                state: KalmanState(
                    state: Vector<2>([0, 0]),
                    uncertainty: Matrix<2, 2>([[1e-6, 0], [0, 1e-8]]),
                    time: base
                ),
                clockWander: 1e-8,
                noiseEstimator: noiseEstimator,
                desiredPollInterval: PollIntervalLimits.default.min,
                lastMeasurement: measurement(delay: delay, offset: 0.0, localtime: base),
                lastIter: base
            )
        )

        source.processFrequencySteering(
            time: base + NTPDuration(seconds: 5.0),
            steer: 200e-6,
            period: nil
        )
        #expect(
            abs(
                source.snapshot(index: ClockId(0), config: KalmanConfig(), period: nil)!.state.frequency
                    - -200e-6
            ) < 1e-10
        )
        #expect(
            abs(source.snapshot(index: ClockId(0), config: KalmanConfig(), period: nil)!.state.offset)
                < 1e-8
        )

        source.processFrequencySteering(
            time: base + NTPDuration(seconds: 10.0),
            steer: -200e-6,
            period: nil
        )
        #expect(
            abs(
                source.snapshot(index: ClockId(0), config: KalmanConfig(), period: nil)!.state.frequency
            )
                < 1e-10
        )
        #expect(
            abs(
                source.snapshot(index: ClockId(0), config: KalmanConfig(), period: nil)!.state.offset
                    - -1e-3
            ) < 1e-8
        )
    }

    private func sourceInit<N: MeasurementNoiseEstimator>(
        noiseEstimator: N,
        delay: N.MeasurementDelay
    ) {
        let base: Timestamp64 = .zero
        var source = SourceState.starting(with: noiseEstimator)
        #expect(source.snapshot(index: ClockId(0), config: KalmanConfig(), period: nil) == nil)

        for i in 0..<8 {
            _ = source.updateSelf(
                sourceConfig: SourceConfig(),
                KalmanConfig: KalmanConfig(),
                measurement: measurement(
                    delay: delay,
                    offset: Double(i) * 1e-3,
                    localtime: base + NTPDuration(seconds: 1000.0)
                ),
                period: nil
            )
            // ntpd-rs only asserts this after the first 7 updates. The 8th
            // is the one that transitions Initial -> Stable, at which
            // point frequencyVariance becomes the real initial estimate
            // (small) rather than the "still averaging" placeholder.
            if i < 7 {
                #expect(
                    source.snapshot(index: ClockId(0), config: KalmanConfig(), period: nil)!.state
                        .frequencyVariance > 1.0
                )
            }
        }

        #expect(
            abs(
                source.snapshot(index: ClockId(0), config: KalmanConfig(), period: nil)!.state.offset
                    - 3.5e-3
            ) < 1e-7
        )
        #expect(
            source.snapshot(index: ClockId(0), config: KalmanConfig(), period: nil)!.state
                .offsetVariance - 1e-6 > 0
        )
    }

    @Test("initial-phase averaging settles to the mean offset (AveragingBuffer)")
    func initNormal() {
        sourceInit(
            noiseEstimator: averagingBuffer([0, 0, 0, 0, 0.875e-6, 0.875e-6, 0.875e-6, 0.875e-6]),
            delay: .zero
        )
    }

    @Test("initial-phase averaging settles to the mean offset (FixedMeasurementNoise)")
    func initConstantNoiseEstimate() {
        sourceInit(noiseEstimator: FixedMeasurementNoise(precision: 1e-3, accuracy: 0.0), delay: ())
    }

    @Test("offset steering during initial-phase averaging shifts pending samples")
    func steerDuringInit() {
        let base: Timestamp64 = .zero
        var source = SourceState.starting(with: AveragingBuffer())
        #expect(source.snapshot(index: ClockId(0), config: KalmanConfig(), period: nil) == nil)

        func update(_ offsetMillis: Double) {
            _ = source.updateSelf(
                sourceConfig: SourceConfig(),
                KalmanConfig: KalmanConfig(),
                measurement: measurement(
                    delay: .zero,
                    offset: offsetMillis * 1e-3,
                    localtime: base + NTPDuration(seconds: 1000.0)
                ),
                period: nil
            )
        }
        func expectLargeFrequencyVariance() {
            #expect(
                source.snapshot(index: ClockId(0), config: KalmanConfig(), period: nil)!.state
                    .frequencyVariance > 1.0
            )
        }

        update(4)
        expectLargeFrequencyVariance()
        update(5)
        expectLargeFrequencyVariance()
        update(6)
        expectLargeFrequencyVariance()
        update(7)

        source.processOffsetSteering(4e-3, period: nil)
        expectLargeFrequencyVariance()

        update(4)
        expectLargeFrequencyVariance()
        update(5)
        expectLargeFrequencyVariance()
        update(6)
        expectLargeFrequencyVariance()
        update(7)

        #expect(
            abs(
                source.snapshot(index: ClockId(0), config: KalmanConfig(), period: nil)!.state.offset
                    - 3.5e-3
            ) < 1e-7
        )
        #expect(
            source.snapshot(index: ClockId(0), config: KalmanConfig(), period: nil)!.state
                .offsetVariance - 1e-6 > 0
        )
    }

    @Test("poll interval widens/narrows based on measurement weight and delta")
    func pollDurationVariation() {
        let config = SourceConfig()
        var KalmanConfig = KalmanConfig()
        KalmanConfig.pollIntervalHysteresis = 2

        let base: Timestamp64 = .zero
        var source = SourceFilter(
            state: KalmanState(
                state: Vector<2>([0, 0]),
                uncertainty: Matrix<2, 2>([[1e-6, 0], [0, 1e-8]]),
                time: base
            ),
            clockWander: 1e-8,
            noiseEstimator: averagingBuffer([0, 0, 0, 0, 0.875e-6, 0.875e-6, 0.875e-6, 0.875e-6]),
            desiredPollInterval: PollIntervalLimits.default.min,
            lastMeasurement: measurement(delay: .zero, offset: 0.0, localtime: base),
            lastIter: base
        )

        let baseInterval = source.desiredPollInterval.asDuration().toSeconds()
        let pollUp = source.desiredPollInterval.inc(PollIntervalLimits.default)
        let midWeight =
            (KalmanConfig.pollIntervalHighWeight + KalmanConfig.pollIntervalLowWeight) / 2

        source.updateDesiredPoll(
            sourceConfig: config,
            KalmanConfig: KalmanConfig,
            p: 1.0,
            weight: 1.0,
            measurementPeriod: baseInterval * 2
        )
        #expect(source.pollScore == 0)
        #expect(source.desiredPollInterval == PollIntervalLimits.default.min)

        source.updateDesiredPoll(
            sourceConfig: config,
            KalmanConfig: KalmanConfig,
            p: 1.0,
            weight: 0.0,
            measurementPeriod: baseInterval * 2
        )
        #expect(source.pollScore == -1)
        #expect(source.desiredPollInterval == PollIntervalLimits.default.min)

        source.updateDesiredPoll(
            sourceConfig: config,
            KalmanConfig: KalmanConfig,
            p: 1.0,
            weight: 0.0,
            measurementPeriod: baseInterval * 2
        )
        #expect(source.pollScore == 0)
        #expect(source.desiredPollInterval == pollUp)

        source.updateDesiredPoll(
            sourceConfig: config,
            KalmanConfig: KalmanConfig,
            p: 1.0,
            weight: 1.0,
            measurementPeriod: baseInterval * 3
        )
        #expect(source.pollScore == 0)
        #expect(source.desiredPollInterval == pollUp)

        source.updateDesiredPoll(
            sourceConfig: config,
            KalmanConfig: KalmanConfig,
            p: 1.0,
            weight: 0.0,
            measurementPeriod: baseInterval
        )
        #expect(source.pollScore == 0)
        #expect(source.desiredPollInterval == pollUp)

        source.updateDesiredPoll(
            sourceConfig: config,
            KalmanConfig: KalmanConfig,
            p: 0.0,
            weight: 0.0,
            measurementPeriod: baseInterval * 3
        )
        #expect(source.pollScore == 0)
        #expect(source.desiredPollInterval == PollIntervalLimits.default.min)

        source.updateDesiredPoll(
            sourceConfig: config,
            KalmanConfig: KalmanConfig,
            p: 1.0,
            weight: 0.0,
            measurementPeriod: baseInterval * 2
        )
        #expect(source.pollScore == -1)
        #expect(source.desiredPollInterval == PollIntervalLimits.default.min)

        source.updateDesiredPoll(
            sourceConfig: config,
            KalmanConfig: KalmanConfig,
            p: 1.0,
            weight: 0.0,
            measurementPeriod: baseInterval * 2
        )
        #expect(source.pollScore == 0)
        #expect(source.desiredPollInterval == pollUp)

        source.updateDesiredPoll(
            sourceConfig: config,
            KalmanConfig: KalmanConfig,
            p: 1.0,
            weight: 1.0,
            measurementPeriod: baseInterval
        )
        #expect(source.pollScore == 1)
        #expect(source.desiredPollInterval == pollUp)

        source.updateDesiredPoll(
            sourceConfig: config,
            KalmanConfig: KalmanConfig,
            p: 1.0,
            weight: 1.0,
            measurementPeriod: baseInterval
        )
        #expect(source.pollScore == 0)
        #expect(source.desiredPollInterval == PollIntervalLimits.default.min)

        source.updateDesiredPoll(
            sourceConfig: config,
            KalmanConfig: KalmanConfig,
            p: 1.0,
            weight: 0.0,
            measurementPeriod: baseInterval
        )
        #expect(source.pollScore == -1)
        #expect(source.desiredPollInterval == PollIntervalLimits.default.min)

        source.updateDesiredPoll(
            sourceConfig: config,
            KalmanConfig: KalmanConfig,
            p: 1.0,
            weight: midWeight,
            measurementPeriod: baseInterval
        )
        #expect(source.pollScore == 0)
        #expect(source.desiredPollInterval == PollIntervalLimits.default.min)

        source.updateDesiredPoll(
            sourceConfig: config,
            KalmanConfig: KalmanConfig,
            p: 1.0,
            weight: 1.0,
            measurementPeriod: baseInterval
        )
        #expect(source.pollScore == 1)
        #expect(source.desiredPollInterval == PollIntervalLimits.default.min)

        source.updateDesiredPoll(
            sourceConfig: config,
            KalmanConfig: KalmanConfig,
            p: 1.0,
            weight: midWeight,
            measurementPeriod: baseInterval
        )
        #expect(source.pollScore == 0)
        #expect(source.desiredPollInterval == PollIntervalLimits.default.min)
    }

    @Test("wander estimate adapts to measurement fit quality")
    func wanderEstimation() {
        var KalmanConfig = KalmanConfig()
        KalmanConfig.precisionHysteresis = 2
        let midProbability =
            (KalmanConfig.precisionHighProbability + KalmanConfig.precisionLowProbability) / 2.0

        let base: Timestamp64 = .zero
        var source = SourceFilter(
            state: KalmanState(
                state: Vector<2>([0, 0]),
                uncertainty: Matrix<2, 2>([[1e-6, 0], [0, 1e-8]]),
                time: base
            ),
            clockWander: 1e-8,
            noiseEstimator: averagingBuffer([0, 0, 0, 0, 0.875e-6, 0.875e-6, 0.875e-6, 0.875e-6]),
            desiredPollInterval: PollIntervalLimits.default.min,
            lastMeasurement: measurement(delay: .zero, offset: 0.0, localtime: base),
            lastIter: base
        )

        source.updateWanderEstimate(KalmanConfig: KalmanConfig, p: 1.0, weight: 0.0)
        #expect(source.precisionScore == 0)
        #expect(abs(source.clockWander - 1e-8) < 1e-12)

        source.updateWanderEstimate(KalmanConfig: KalmanConfig, p: 1.0, weight: 1.0)
        #expect(source.precisionScore == -1)
        #expect(abs(source.clockWander - 1e-8) < 1e-12)

        source.updateWanderEstimate(KalmanConfig: KalmanConfig, p: 1.0, weight: 1.0)
        #expect(source.precisionScore == 0)
        #expect(abs(source.clockWander - 0.25e-8) < 1e-12)

        source.updateWanderEstimate(KalmanConfig: KalmanConfig, p: 0.0, weight: 0.0)
        #expect(source.precisionScore == 1)
        #expect(abs(source.clockWander - 0.25e-8) < 1e-12)

        source.updateWanderEstimate(KalmanConfig: KalmanConfig, p: 0.0, weight: 1.0)
        #expect(source.precisionScore == 0)
        #expect(abs(source.clockWander - 1e-8) < 1e-12)

        source.updateWanderEstimate(KalmanConfig: KalmanConfig, p: 0.0, weight: 0.0)
        #expect(source.precisionScore == 1)
        #expect(abs(source.clockWander - 1e-8) < 1e-12)

        source.updateWanderEstimate(KalmanConfig: KalmanConfig, p: midProbability, weight: 0.0)
        #expect(source.precisionScore == 0)
        #expect(abs(source.clockWander - 1e-8) < 1e-12)

        source.updateWanderEstimate(KalmanConfig: KalmanConfig, p: 1.0, weight: 1.0)
        #expect(source.precisionScore == -1)
        #expect(abs(source.clockWander - 1e-8) < 1e-12)

        source.updateWanderEstimate(KalmanConfig: KalmanConfig, p: midProbability, weight: 0.0)
        #expect(source.precisionScore == 0)
        #expect(abs(source.clockWander - 1e-8) < 1e-12)
    }
}
