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
import Testing

@testable import Sync

struct KalmanClockControllerTests {

    var logger = Logger(label: "KalmanClockControllerTests")

    init() {
        // Turn down logging for tests to avoid noisy output
        self.logger.logLevel = .critical
    }

    final class TestClock: NTPClock, @unchecked Sendable {
        var hasSteered = false
        var isSynchronised = false
        var currentTime: Timestamp64

        init(currentTime: Timestamp64) { self.currentTime = currentTime }

        func now() throws -> Timestamp64 { currentTime }
        func setFrequency(_ freq: Double) throws -> Timestamp64 {
            hasSteered = true
            return currentTime
        }
        func getFrequency() throws -> Double { 0 }
        func stepClock(_ offset: NTPDuration) throws -> Timestamp64 {
            hasSteered = true
            return currentTime
        }
        func disableNtpAlgorithm() throws {}
        func errorEstimateUpdate(estimatedError: NTPDuration, maximumError: NTPDuration) throws {}
        func statusUpdate(_ leap: LeapIndicator) throws {}
        func setSynchronised(_ synchronised: Bool) throws { self.isSynchronised = synchronised }
    }

    private static func boilerplateSnapshot(
        _ clock: ClockId,
        at time: Timestamp64,
        uncertainty: Double = 1e-18,
        stratum: UInt8 = 1
    ) -> SourceSnapshot {
        SourceSnapshot(
            index: clock,
            state: KalmanState(
                state: Vector<2>([0, 0]),
                uncertainty: Matrix<2, 2>([[uncertainty, 0], [0, uncertainty]]),
                time: time
            ),
            wander: 0,
            delay: 0,
            period: nil,
            sourceUncertainty: .zero,
            sourceDelay: .zero,
            leapIndicator: .normal,
            synchronised: true,
            stratum: stratum,
            lastUpdate: time
        )
    }

    @Test("in_startup clears after the first accepted measurement")
    func startupFlagUnsets() async throws {
        var SynchronisationConfig = SynchronisationConfig()
        SynchronisationConfig.minimumAgreeingSources = 1
        let KalmanConfig = KalmanConfig()
        let sourceConfig = SourceConfig()

        let testClock = TestClock(currentTime: .zero)
        let algo = try KalmanClockController(
            clock: testClock,
            synchronisationConfig: SynchronisationConfig,
            kalmanConfig: KalmanConfig,
            logger: self.logger
        )

        testClock.hasSteered = false  // ignore startup steer of frequency

        var source = await algo.addSource(ClockId(0), sourceConfig: sourceConfig)
        await algo.sourceUpdate(ClockId(0), usable: true)

        let startedInStartup = await algo.inStartup
        #expect(startedInStartup)

        var noise = 1e-9
        while !testClock.hasSteered {
            testClock.currentTime += NTPDuration(seconds: 1.0)
            noise += 1e-9

            let message = source.handle(
                measurement: InternalMeasurement(
                    delay: NTPDuration(seconds: 0.001 + noise),
                    offset: NTPDuration(seconds: 1700.0 + noise),
                    localtime: testClock.currentTime,
                    rootDelay: .zero,
                    rootDispersion: .zero,
                    leap: .normal,
                    synchronised: true,
                    precision: 0,
                    stratum: 1
                )
            )
            if let message {
                let actions = try await algo.sourceMessage(ClockId(0), message: message)
                if let sourceMessage = actions.sourceMessage {
                    source.handle(message: sourceMessage)
                }
            }
        }

        let endedInStartup = await algo.inStartup
        let timedata = await algo.timedata
        #expect(!endedInStartup)
        #expect(timedata.leapIndicator == .normal)
        #expect(timedata.rootDelay != .zero)
        #expect(timedata.rootVarianceBase != 0.0)
    }

    @Test("a slew (change below step_threshold) doesn't add to accumulated_steps")
    func slewsDontAccumulate() async throws {
        var SynchronisationConfig = SynchronisationConfig()
        SynchronisationConfig.minimumAgreeingSources = 1
        SynchronisationConfig.singleStepPanicThreshold = StepThreshold(forward: nil, backward: nil)

        var KalmanConfig = KalmanConfig()
        KalmanConfig.stepThreshold = 1800.0

        let testClock = TestClock(currentTime: .zero)
        let algo = try KalmanClockController(
            clock: testClock,
            synchronisationConfig: SynchronisationConfig,
            kalmanConfig: KalmanConfig,
            logger: self.logger
        )

        await algo.setInStartupForTest(false)
        _ = try await algo.steerOffset(change: 1000.0, freqDelta: 0.0)

        let timedata = await algo.timedata
        #expect(timedata.accumulatedSteps == .zero)
    }

    @Test("accumulated steps trigger the panic threshold across separate steers")
    func jumpsAddAbsolutely() async throws {
        var SynchronisationConfig = SynchronisationConfig()
        SynchronisationConfig.minimumAgreeingSources = 1
        SynchronisationConfig.singleStepPanicThreshold = StepThreshold(forward: nil, backward: nil)
        SynchronisationConfig.accumulatedStepPanicThreshold = NTPDuration(seconds: 1800.0)

        let KalmanConfig = KalmanConfig()
        let testClock = TestClock(currentTime: .zero)
        let algo = try KalmanClockController(
            clock: testClock,
            synchronisationConfig: SynchronisationConfig,
            kalmanConfig: KalmanConfig,
            logger: self.logger
        )

        await algo.setInStartupForTest(false)
        _ = try await algo.steerOffset(change: 1000.0, freqDelta: 0.0)

        await #expect(throws: KalmanControllerError.self) {
            _ = try await algo.steerOffset(change: -1000.0, freqDelta: 0.0)
        }
    }

    @Test("an offset jump updates all sources' state, respecting each source's period")
    func jumpsUpdateState() async throws {
        let SynchronisationConfig = SynchronisationConfig()
        let KalmanConfig = KalmanConfig()
        let testClock = TestClock(currentTime: .zero)
        let algo = try KalmanClockController(
            clock: testClock,
            synchronisationConfig: SynchronisationConfig,
            kalmanConfig: KalmanConfig,
            logger: logger
        )

        let snapshot0 = SourceSnapshot(
            index: ClockId(0),
            state: KalmanState(
                state: Vector<2>([0, 0]),
                uncertainty: Matrix<2, 2>([[1e-18, 0], [0, 1e-18]]),
                time: .zero
            ),
            wander: 0,
            delay: 0,
            period: nil,
            sourceUncertainty: .zero,
            sourceDelay: .zero,
            leapIndicator: .normal,
            synchronised: true,
            stratum: 1,
            lastUpdate: .zero
        )
        let snapshot1 = SourceSnapshot(
            index: ClockId(1),
            state: KalmanState(
                state: Vector<2>([0, 0]),
                uncertainty: Matrix<2, 2>([[1e-18, 0], [0, 1e-18]]),
                time: .zero
            ),
            wander: 0,
            delay: 0,
            period: 3.0,
            sourceUncertainty: .zero,
            sourceDelay: .zero,
            leapIndicator: .normal,
            synchronised: true,
            stratum: 1,
            lastUpdate: .zero
        )
        await algo.setSourceForTest(ClockId(0), snapshot: snapshot0, usable: true)
        await algo.setSourceForTest(ClockId(1), snapshot: snapshot1, usable: true)

        _ = try await algo.steerOffset(change: 100.0, freqDelta: 0.0)

        let sources = await algo.sources
        #expect(sources[ClockId(0)]?.snapshot?.state.offset == -100.0)
        #expect(sources[ClockId(1)]?.snapshot?.state.offset == -1.0)
        #expect(sources[ClockId(0)]?.snapshot?.state.time == Timestamp64(.zero) + NTPDuration(seconds: 100.0))
    }

    @Test("a frequency steer updates all sources' state")
    func freqsteerUpdateState() async throws {
        let SynchronisationConfig = SynchronisationConfig()
        let KalmanConfig = KalmanConfig()
        let testClock = TestClock(currentTime: .zero)
        let algo = try KalmanClockController(
            clock: testClock,
            synchronisationConfig: SynchronisationConfig,
            kalmanConfig: KalmanConfig,
            logger: logger
        )

        let snapshot0 = Self.boilerplateSnapshot(ClockId(0), at: .zero)
        await algo.setSourceForTest(ClockId(0), snapshot: snapshot0, usable: true)

        _ = try await algo.steerFrequency(change: 1e-6)

        let sources = await algo.sources
        #expect(sources[ClockId(0)]!.snapshot!.state.frequency - -1e-6 < 1e-12)
    }

    @Test("a large backward jump during startup exceeds the panic threshold")
    func backwardStepPanicsBeforeSteer() async throws {
        var SynchronisationConfig = SynchronisationConfig()
        SynchronisationConfig.minimumAgreeingSources = 1
        SynchronisationConfig.startupStepPanicThreshold = StepThreshold(
            forward: nil,
            backward: NTPDuration(seconds: 1800.0)
        )

        let KalmanConfig = KalmanConfig()
        let sourceConfig = SourceConfig()
        let testClock = TestClock(currentTime: .zero)
        let algo = try KalmanClockController(
            clock: testClock,
            synchronisationConfig: SynchronisationConfig,
            kalmanConfig: KalmanConfig,
            logger: logger
        )

        var source = await algo.addSource(ClockId(0), sourceConfig: sourceConfig)
        await algo.sourceUpdate(ClockId(0), usable: true)

        testClock.currentTime += NTPDuration(seconds: 1.0)
        let message = source.handle(
            measurement: InternalMeasurement(
                delay: NTPDuration(seconds: 0.001 - 1e-9),
                offset: NTPDuration(seconds: -3600.0 - 1e-9),
                localtime: testClock.currentTime,
                rootDelay: .zero,
                rootDispersion: .zero,
                leap: .normal,
                synchronised: true,
                precision: 0,
                stratum: 1
            )
        )

        let sourceMessage = try #require(message)
        await #expect(throws: KalmanControllerError.self) {
            _ = try await algo.sourceMessage(ClockId(0), message: sourceMessage)
        }
    }

    @Test("A zero magnitude offset slew does not produce a NaN nextUpdate")
    func zeroOffsetSlew() async throws {
        let synchronisationConfig = SynchronisationConfig()
        let kalmanConfig = KalmanConfig()
        let testClock = TestClock(currentTime: .zero)
        let controller = try KalmanClockController(
            clock: testClock,
            synchronisationConfig: synchronisationConfig,
            kalmanConfig: kalmanConfig,
            logger: logger
        )
        let update = try await controller.steerOffset(change: 0.0, freqDelta: 0.0)
        #expect(update.nextUpdate == nil)
    }

    @Test("Consensus marks the system clock as synchronised")
    func synchronisedClock() async throws {
        var synchronisationConfig = SynchronisationConfig()
        synchronisationConfig.minimumAgreeingSources = 1
        let kalmanConfig = KalmanConfig()
        let testClock = TestClock(currentTime: .zero)
        let algo = try KalmanClockController(
            clock: testClock,
            synchronisationConfig: synchronisationConfig,
            kalmanConfig: kalmanConfig
        )
        #expect(!testClock.isSynchronised)

        let snapshot = Self.boilerplateSnapshot(ClockId(0), at: .zero)
        await algo.setSourceForTest(ClockId(0), snapshot: snapshot, usable: true)
        _ = try await algo.sourceMessage(ClockId(0), message: KalmanSourceMessage(snapshot))
        #expect(testClock.isSynchronised)
    }

    @Test("A step is queued for every source, not only the one that triggered it")
    func steersReachAllSources() async throws {
        var SynchronisationConfig = SynchronisationConfig()
        SynchronisationConfig.minimumAgreeingSources = 1
        SynchronisationConfig.singleStepPanicThreshold = StepThreshold(forward: nil, backward: nil)
        let KalmanConfig = KalmanConfig()
        let sourceConfig = SourceConfig()

        let testClock = TestClock(currentTime: .zero)
        let algo = try KalmanClockController(
            clock: testClock,
            synchronisationConfig: SynchronisationConfig,
            kalmanConfig: KalmanConfig,
            logger: logger
        )

        _ = await algo.addSource(ClockId(0), sourceConfig: sourceConfig)
        _ = await algo.addSource(ClockId(1), sourceConfig: sourceConfig)
        await algo.setInStartupForTest(false)

        _ = try await algo.steerOffset(change: 1.0, freqDelta: 0.0)

        // The source that did not trigger the steer still has to learn the local clock moved,
        // otherwise its filter keeps estimating against a clock position that no longer exists.
        let queued = await algo.takePendingSteers(ClockId(1))
        #expect(queued.count == 1)
        let steerMessage = try #require(queued.first)
        guard case .step(let steer) = steerMessage else {
            Issue.record("expected a step steer, got \(steerMessage)")
            return
        }
        #expect(steer == 1.0)

        // The triggering source is queued too - the queue is the only delivery mechanism.
        let ownQueue = await algo.takePendingSteers(ClockId(0))
        #expect(ownQueue.count == 1)

        // Taking drains, so a steer is never applied twice.
        let drainedAgain = await algo.takePendingSteers(ClockId(1))
        #expect(drainedAgain.isEmpty)
    }

    @Test("a source added after a steer does not inherit it")
    func lateSourceOwesNoSteers() async throws {
        var SynchronisationConfig = SynchronisationConfig()
        SynchronisationConfig.minimumAgreeingSources = 1
        SynchronisationConfig.singleStepPanicThreshold = StepThreshold(forward: nil, backward: nil)
        let KalmanConfig = KalmanConfig()
        let sourceConfig = SourceConfig()

        let testClock = TestClock(currentTime: .zero)
        let algo = try KalmanClockController(
            clock: testClock,
            synchronisationConfig: SynchronisationConfig,
            kalmanConfig: KalmanConfig,
            logger: logger
        )

        _ = await algo.addSource(ClockId(0), sourceConfig: sourceConfig)
        await algo.setInStartupForTest(false)
        _ = try await algo.steerOffset(change: 1.0, freqDelta: 0.0)
        _ = await algo.addSource(ClockId(1), sourceConfig: sourceConfig)
        let queued = await algo.takePendingSteers(ClockId(1))
        #expect(queued.isEmpty)
    }

    @Test("A combine sets the system peer, and removing that source clears it")
    func systemPeerIsTracked() async throws {
        var SynchronisationConfig = SynchronisationConfig()
        SynchronisationConfig.minimumAgreeingSources = 1
        let KalmanConfig = KalmanConfig()

        let testClock = TestClock(currentTime: .zero)
        let algo = try KalmanClockController(
            clock: testClock,
            synchronisationConfig: SynchronisationConfig,
            kalmanConfig: KalmanConfig,
            logger: logger
        )

        let at = Timestamp64(UInt64(1_000) << 32)
        let snapshot = Self.boilerplateSnapshot(ClockId(0), at: at, stratum: 3)
        await algo.setSourceForTest(ClockId(0), snapshot: snapshot, usable: true)
        #expect(await algo.currentSnapshot().systemPeer == nil)

        _ = try await algo.sourceMessage(ClockId(0), message: KalmanSourceMessage(snapshot))
        #expect(await algo.currentSnapshot().systemPeer == ClockId(0))
        #expect(await algo.currentSnapshot().stratum == 4)

        #expect(await algo.removeSource(ClockId(0)) == 0)
        #expect(await algo.currentSnapshot().systemPeer == nil)
        #expect(await algo.currentSnapshot().stratum == nil)
    }

    @Test("Consensus is recorded, and a failed round doesn't change it")
    func consensusIsTracked() async throws {
        var SynchronisationConfig = SynchronisationConfig()
        SynchronisationConfig.minimumAgreeingSources = 1
        let KalmanConfig = KalmanConfig()

        let testClock = TestClock(currentTime: .zero)
        let algo = try KalmanClockController(
            clock: testClock,
            synchronisationConfig: SynchronisationConfig,
            kalmanConfig: KalmanConfig,
            logger: logger
        )

        // No consensus yet.
        #expect(await algo.lastConsensus == nil)

        let at = Timestamp64(UInt64(1_000) << 32)
        let snapshot = Self.boilerplateSnapshot(ClockId(0), at: at)
        await algo.setSourceForTest(ClockId(0), snapshot: snapshot, usable: true)
        _ = try await algo.sourceMessage(ClockId(0), message: KalmanSourceMessage(snapshot))
        #expect(await algo.lastConsensus == at)

        // A round that reaches no consensus must leave the record alone - the elapsed time
        // reported on loss is measured from it.
        await algo.sourceUpdate(ClockId(0), usable: false)
        _ = try await algo.sourceMessage(ClockId(0), message: KalmanSourceMessage(snapshot))
        #expect(await algo.lastConsensus == at)
    }

    @Test("Prolonged loss of consensus tells the kernel the clock is unsynchronised")
    func consensusLossClearsKernelFlag() async throws {
        var SynchronisationConfig = SynchronisationConfig()
        SynchronisationConfig.minimumAgreeingSources = 1
        SynchronisationConfig.consensusLossWarning = NTPDuration(seconds: 1.0)
        let KalmanConfig = KalmanConfig()

        let testClock = TestClock(currentTime: .zero)
        let algo = try KalmanClockController(
            clock: testClock,
            synchronisationConfig: SynchronisationConfig,
            kalmanConfig: KalmanConfig,
            logger: logger
        )

        let at = Timestamp64(UInt64(1_000) << 32)
        let snapshot = Self.boilerplateSnapshot(ClockId(0), at: at)
        await algo.setSourceForTest(ClockId(0), snapshot: snapshot, usable: true)
        _ = try await algo.sourceMessage(ClockId(0), message: KalmanSourceMessage(snapshot))
        #expect(testClock.isSynchronised)

        let later = Self.boilerplateSnapshot(ClockId(0), at: Timestamp64(UInt64(1_060) << 32))
        await algo.sourceUpdate(ClockId(0), usable: false)
        _ = try await algo.sourceMessage(ClockId(0), message: KalmanSourceMessage(later))
        #expect(!testClock.isSynchronised)
    }

    @Test("A periodic source is never advertised as the system peer, even when ranked first")
    func periodicSourceIsNotSystemPeer() async throws {
        var SynchronisationConfig = SynchronisationConfig()
        SynchronisationConfig.minimumAgreeingSources = 1
        let KalmanConfig = KalmanConfig()
        let sourceConfig = SourceConfig()

        let testClock = TestClock(currentTime: .zero)
        let algo = try KalmanClockController(
            clock: testClock,
            synchronisationConfig: SynchronisationConfig,
            kalmanConfig: KalmanConfig,
            logger: logger
        )

        _ = await algo.addSource(ClockId(1), sourceConfig: sourceConfig)
        _ = await algo.addPeriodicSource(
            ClockId(2),
            sourceConfig: sourceConfig,
            noise: FixedMeasurementNoise(precision: 1e-9, accuracy: 0)
        )

        let at = Timestamp64(UInt64(1_000) << 32)
        let ntp = Self.boilerplateSnapshot(ClockId(1), at: at, uncertainty: 1e-12, stratum: 2)
        var pps = Self.boilerplateSnapshot(ClockId(2), at: at)
        pps.period = 1.0
        await algo.setSourceForTest(ClockId(1), snapshot: ntp, usable: true)
        await algo.setSourceForTest(ClockId(2), snapshot: pps, usable: true)

        let update = try await algo.sourceMessage(ClockId(1), message: KalmanSourceMessage(ntp))
        // The periodic source must actually outrank the other, or this proves nothing
        #expect(update.usedSources == [ClockId(2), ClockId(1)])
        #expect(await algo.currentSnapshot().systemPeer == ClockId(1))
        #expect(await algo.currentSnapshot().stratum == 3)
    }

}
