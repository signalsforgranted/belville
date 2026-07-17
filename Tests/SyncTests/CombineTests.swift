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
import Testing

@testable import Sync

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
            time: Timestamp64()
        ),
        wander: 0,
        delay: 0,
        period: nil,
        sourceUncertainty: NTPDuration(seconds: sourceUncertainty),
        sourceDelay: NTPDuration(seconds: 0.01),
        leapIndicator: .normal,
        lastUpdate: Timestamp64(0)
    )
}

@Test func emptyCombine() {
    let syncConfig = SyncConfig()
    #expect(combine(selection: [], config: syncConfig) == nil)
}

func singleCombine() {
    let selected = [
        snapshot(
            state: Vector<2>([0, 0]),
            uncertainty: Matrix<2, 2>([[1e-6, 0], [0, 1e-12]]),
            sourceUncertainty: 1e-3
        )
    ]

    let syncConfig = SyncConfig()
    let result = combine(selection: selected, config: syncConfig)
    #expect(abs(result!.estimate.offsetVariance - 2e-6) < 1e-12)

}
