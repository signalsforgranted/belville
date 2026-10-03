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

struct CombineTests {
    func snapshot(
        state: Vector<2>,
        uncertainty: Matrix<2, 2>,
        sourceUncertainty: Double,
        index: ClockId = ClockId(0)
    ) -> SourceSnapshot {
        SourceSnapshot(
            index: index,
            state: KalmanState(
                state: state,
                uncertainty: uncertainty,
                time: .zero
            ),
            wander: 0,
            delay: 0,
            period: nil,
            sourceUncertainty: NTPDuration(seconds: sourceUncertainty),
            sourceDelay: NTPDuration(seconds: 0.01),
            leapIndicator: .normal,
            synchronised: true,
            stratum: 1,
            lastUpdate: .zero
        )
    }

    private func snapshot(leap: LeapIndicator) -> SourceSnapshot {
        SourceSnapshot(
            index: ClockId(0),
            state: KalmanState(
                state: Vector<2>([0, 0]),
                uncertainty: Matrix<2, 2>([[1e-6, 0], [0, 1e-12]]),
                time: .zero
            ),
            wander: 0,
            delay: 0,
            period: nil,
            sourceUncertainty: .zero,
            sourceDelay: .zero,
            leapIndicator: leap,
            synchronised: true,
            stratum: 1,
            lastUpdate: .zero
        )
    }

    @Test func emptyCombine() {
        let kalmanConfig = KalmanConfig()
        #expect(combine(selection: [], config: kalmanConfig) == nil)
    }

    @Test func singleCombine() {
        let selected = [
            snapshot(
                state: Vector<2>([0, 0]),
                uncertainty: Matrix<2, 2>([[1e-6, 0], [0, 1e-12]]),
                sourceUncertainty: 1e-3
            )
        ]

        let kalmanConfig = KalmanConfig()
        let result = combine(selection: selected, config: kalmanConfig)
        #expect(abs(result!.estimate.offsetVariance - 2e-6) < 1e-12)

    }

    // TODO: Enable testing once ``kalmanConfig`` has patterns to permit updating of
    // configuration values, presently all are `let`.
    func multiple() {
        let selected = [
            snapshot(
                state: Vector<2>([0, 0]),
                uncertainty: Matrix<2, 2>([[1e-6, 0], [0, 1e-12]]),
                sourceUncertainty: 1e-3
            ),
            snapshot(
                state: Vector<2>([1e-3, 0]),
                uncertainty: Matrix<2, 2>([[1e-6, 0], [0, 1e-12]]),
                sourceUncertainty: 1e-3
            ),
        ]

        let kalmanConfig = KalmanConfig()
        var result = combine(selection: selected, config: kalmanConfig)!
        #expect(abs(result.estimate.offset - 5e-4) < 1e-8)
        #expect(abs(result.estimate.frequency) < 1e-8)
        #expect(abs(result.estimate.offsetVariance - 1e-6) < 1e-12)
        #expect(abs(result.estimate.frequencyVariance - 5e-13) < 1e-16)

        //kalmanConfig.ignoreServerDispersion = true
        result = combine(selection: selected, config: kalmanConfig)!
        #expect(abs(result.estimate.offset - 5e-4) < 1e-8)
        #expect(abs(result.estimate.frequency) < 1e-8)
        #expect(abs(result.estimate.offsetVariance - 5e-7) < 1e-12)
        #expect(abs(result.estimate.frequencyVariance - 5e-13) < 1e-16)
    }

    @Test func sortOrder() {
        let kalmanConfig = KalmanConfig()

        var selected = [
            snapshot(
                state: Vector<2>([0, 0]),
                uncertainty: Matrix<2, 2>([[1e-6, 0], [0, 1e-12]]),
                sourceUncertainty: 1e-3,
                index: ClockId(0)
            ),
            snapshot(
                state: Vector<2>([1e-3, 0]),
                uncertainty: Matrix<2, 2>([[2e-6, 0], [0, 2e-12]]),
                sourceUncertainty: 1e-3,
                index: ClockId(1)
            ),
        ]
        var result = combine(selection: selected, config: kalmanConfig)!
        #expect(result.sources == [ClockId(0), ClockId(1)])

        selected = [
            snapshot(
                state: Vector<2>([1e-3, 0]),
                uncertainty: Matrix<2, 2>([[2e-6, 0], [0, 2e-12]]),
                sourceUncertainty: 1e-3,
                index: ClockId(0)
            ),
            snapshot(
                state: Vector<2>([0, 0]),
                uncertainty: Matrix<2, 2>([[1e-6, 0], [0, 1e-12]]),
                sourceUncertainty: 1e-3,
                index: ClockId(1)
            ),
        ]
        result = combine(selection: selected, config: kalmanConfig)!
        #expect(result.sources == [ClockId(1), ClockId(0)])
    }

    @Test func combineSortOrder() {
        let kalmanConfig = KalmanConfig()

        var selected = [
            snapshot(
                state: Vector<2>([0, 0]),
                uncertainty: Matrix<2, 2>([[1e-6, 0], [0, 1e-12]]),
                sourceUncertainty: 1e-3,
                index: ClockId(0)
            ),
            snapshot(
                state: Vector<2>([1e-3, 0]),
                uncertainty: Matrix<2, 2>([[2e-6, 0], [0, 2e-12]]),
                sourceUncertainty: 1e-3,
                index: ClockId(1)
            ),
        ]
        var result = combine(selection: selected, config: kalmanConfig)!
        #expect(result.sources == [ClockId(0), ClockId(1)])

        selected = [
            snapshot(
                state: Vector<2>([1e-3, 0]),
                uncertainty: Matrix<2, 2>([[2e-6, 0], [0, 2e-12]]),
                sourceUncertainty: 1e-3,
                index: ClockId(0)
            ),
            snapshot(
                state: Vector<2>([0, 0]),
                uncertainty: Matrix<2, 2>([[1e-6, 0], [0, 1e-12]]),
                sourceUncertainty: 1e-3,
                index: ClockId(1)
            ),
        ]
        result = combine(selection: selected, config: kalmanConfig)!
        #expect(result.sources == [ClockId(1), ClockId(0)])
    }

    @Test func leapVote() {
        let kalmanConfig = KalmanConfig()

        var selected = [
            snapshot(leap: .normal), snapshot(leap: .normal), snapshot(leap: .normal),
        ]
        #expect(
            combine(selection: selected, config: kalmanConfig)!.leapIndicator == .normal
        )

        selected = [snapshot(leap: .subtractSecond), snapshot(leap: .subtractSecond), snapshot(leap: .subtractSecond)]
        #expect(
            combine(selection: selected, config: kalmanConfig)!.leapIndicator == .subtractSecond
        )

        selected = [snapshot(leap: .addSecond), snapshot(leap: .addSecond), snapshot(leap: .addSecond)]
        #expect(
            combine(selection: selected, config: kalmanConfig)!.leapIndicator == .addSecond
        )

        selected = [snapshot(leap: .addSecond), snapshot(leap: .subtractSecond)]
        #expect(combine(selection: selected, config: kalmanConfig)!.leapIndicator == nil)

        selected = [snapshot(leap: .normal), snapshot(leap: .addSecond), snapshot(leap: .addSecond)]
        #expect(
            combine(selection: selected, config: kalmanConfig)!.leapIndicator == .addSecond
        )

        selected = [snapshot(leap: .normal), snapshot(leap: .subtractSecond), snapshot(leap: .addSecond)]
        #expect(combine(selection: selected, config: kalmanConfig)!.leapIndicator == nil)
    }

    @Test func systemPeerIsKeptWhileUsed() {
        // Still used, so it stays even though ClockId(1) now ranks higher
        #expect(systemPeer(current: ClockId(2), used: [ClockId(1), ClockId(2)], excluded: []) == ClockId(2))
    }

    @Test func systemPeerMovesWhenDropped() {
        #expect(systemPeer(current: ClockId(3), used: [ClockId(1), ClockId(2)], excluded: []) == ClockId(1))
        #expect(systemPeer(current: nil, used: [ClockId(1), ClockId(2)], excluded: []) == ClockId(1))
    }

    @Test func systemPeerSkipsExcluded() {
        #expect(systemPeer(current: nil, used: [ClockId(1), ClockId(2)], excluded: [ClockId(1)]) == ClockId(2))
    }

    @Test func systemPeerNone() {
        #expect(systemPeer(current: nil, used: [], excluded: []) == nil)
        #expect(systemPeer(current: ClockId(1), used: [], excluded: []) == nil)
        #expect(systemPeer(current: nil, used: [ClockId(1)], excluded: [ClockId(1)]) == nil)
    }

    @Test("Stratum levels adjust correctly")
    func stratumLevelsAdjust() {
        #expect(stratum(below: 1) == 2)
        #expect(stratum(below: 15) == 16)
        #expect(stratum(below: 0) == 16)
        #expect(stratum(below: 255) == 16)
    }

}
