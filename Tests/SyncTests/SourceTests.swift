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

private func snapshot(
    center: Double,
    uncertainty: Double,
    delay: Double,
    period: Double? = nil
)
    -> SourceSnapshot
{
    SourceSnapshot(
        index: ClockId(0),
        state: KalmanState(
            state: Vector<2>([center, 0.0]),
            uncertainty: Matrix<2, 2>([[sqr(uncertainty), 0], [0, 10e-12]]),
            time: Timestamp64(0)
        ),
        wander: 0,
        delay: delay,
        period: period,
        sourceUncertainty: NTPDuration(seconds: 0.01),
        sourceDelay: NTPDuration(seconds: 0.01),
        leapIndicator: .normal,
        lastUpdate: Timestamp64(0)
    )
}

private func syncConfig(
    maximumSourceUncertainty: Double,
    rangeStatisticalWeight: Double,
    rangeDelayWeight: Double
) -> KalmanConfig {
    var config = KalmanConfig()
    config.maximumSourceUncertainty = maximumSourceUncertainty
    config.rangeStatisticalWeight = rangeStatisticalWeight
    config.rangeDelayWeight = rangeDelayWeight
    return config
}

func minimumAgreeingSourcesEnforced() {
    let candidates = [
        snapshot(center: 0.0, uncertainty: 0.1, delay: 0.1),
        snapshot(center: 0.0, uncertainty: 0.1, delay: 0.1),
        snapshot(center: 0.0, uncertainty: 0.1, delay: 0.1),
        snapshot(center: 0.5, uncertainty: 0.1, delay: 0.1),
        snapshot(center: 0.5, uncertainty: 0.1, delay: 0.1),
    ]
    let algoConfig = syncConfig(
        maximumSourceUncertainty: 3.0,
        rangeStatisticalWeight: 1.0,
        rangeDelayWeight: 1.0
    )

    var syncConfig = SynchronisationConfig()
    syncConfig.minimumAgreeingSources = 3
    #expect(
        SourceSelector.select(
            synchronizationConfig: syncConfig,
            syncConfig: algoConfig,
            candidates: candidates
        ).count
            == 3
    )

    syncConfig.minimumAgreeingSources = 4
    #expect(
        SourceSelector.select(
            synchronizationConfig: syncConfig,
            syncConfig: algoConfig,
            candidates: candidates
        ).count
            == 0
    )
}

@Test("overlap requires both statistical and delay-based error to be considered")
func weighing() {
    // There only is sufficient overlap in this set when both
    // statistical and delay based errors are considered.
    let candidates = [
        snapshot(center: 0.0, uncertainty: 0.01, delay: 0.09),
        snapshot(center: 0.0, uncertainty: 0.09, delay: 0.01),
        snapshot(center: 0.05, uncertainty: 0.01, delay: 0.09),
        snapshot(center: 0.05, uncertainty: 0.09, delay: 0.01),
    ]
    var syncConfig = SynchronizationConfig()
    syncConfig.minimumAgreeingSources = 4

    var algoConfig = syncConfig(
        maximumSourceUncertainty: 1.0,
        rangeStatisticalWeight: 1.0,
        rangeDelayWeight: 0.0
    )
    #expect(
        SourceSelector.select(
            synchronizationConfig: syncConfig,
            syncConfig: algoConfig,
            candidates: candidates
        ).count == 0
    )

    algoConfig = syncConfig(
        maximumSourceUncertainty: 1.0,
        rangeStatisticalWeight: 0.0,
        rangeDelayWeight: 1.0
    )
    #expect(
        SourceSelector.select(
            synchronizationConfig: syncConfig,
            syncConfig: algoConfig,
            candidates: candidates
        ).count == 0
    )

    algoConfig = syncConfig(
        maximumSourceUncertainty: 1.0,
        rangeStatisticalWeight: 1.0,
        rangeDelayWeight: 1.0
    )
    #expect(
        SourceSelector.select(
            synchronizationConfig: syncConfig,
            syncConfig: algoConfig,
            candidates: candidates
        ).count == 4
    )
}

@Test("sources are rejected as the uncertainty bound tightens")
func rejection() {
    let candidates = [
        snapshot(center: 0.0, uncertainty: 1.0, delay: 1.0),
        snapshot(center: 0.0, uncertainty: 0.1, delay: 0.1),
        snapshot(center: 0.0, uncertainty: 0.01, delay: 0.01),
    ]
    var syncConfig = SynchronizationConfig()
    syncConfig.minimumAgreeingSources = 1

    var algoConfig = syncConfig(
        maximumSourceUncertainty: 3.0,
        rangeStatisticalWeight: 1.0,
        rangeDelayWeight: 1.0
    )
    #expect(
        SourceSelector.select(
            synchronizationConfig: syncConfig,
            syncConfig: algoConfig,
            candidates: candidates
        ).count == 3
    )

    algoConfig = syncConfig(
        maximumSourceUncertainty: 0.3,
        rangeStatisticalWeight: 1.0,
        rangeDelayWeight: 1.0
    )
    #expect(
        SourceSelector.select(
            synchronizationConfig: syncConfig,
            syncConfig: algoConfig,
            candidates: candidates
        ).count == 2
    )

    algoConfig = syncConfig(
        maximumSourceUncertainty: 0.03,
        rangeStatisticalWeight: 1.0,
        rangeDelayWeight: 1.0
    )
    #expect(
        SourceSelector.select(
            synchronizationConfig: syncConfig,
            syncConfig: algoConfig,
            candidates: candidates
        ).count == 1
    )

    algoConfig = syncConfig(
        maximumSourceUncertainty: 0.003,
        rangeStatisticalWeight: 1.0,
        rangeDelayWeight: 1.0
    )
    #expect(
        SourceSelector.select(
            synchronizationConfig: syncConfig,
            syncConfig: algoConfig,
            candidates: candidates
        ).count == 0
    )
}

@Test("a tie between disjoint groups selects no group")
func tie() {
    let candidates = [
        snapshot(center: 0.0, uncertainty: 0.1, delay: 0.1),
        snapshot(center: 0.0, uncertainty: 0.1, delay: 0.1),
        snapshot(center: 0.5, uncertainty: 0.1, delay: 0.1),
        snapshot(center: 0.5, uncertainty: 0.1, delay: 0.1),
    ]
    let algoConfig = syncConfig(
        maximumSourceUncertainty: 3.0,
        rangeStatisticalWeight: 1.0,
        rangeDelayWeight: 1.0
    )
    var syncConfig = SynchronizationConfig()
    syncConfig.minimumAgreeingSources = 1

    #expect(
        SourceSelector.select(
            synchronizationConfig: syncConfig,
            syncConfig: algoConfig,
            candidates: candidates
        ).count == 0
    )
}

@Test("periodic sources don't get a vote on the correct time")
func periodicIsIgnored() {
    let candidates = [
        snapshot(center: 0.0, uncertainty: 0.01, delay: 0.01),
        snapshot(center: 0.0, uncertainty: 0.01, delay: 0.01, period: 1.0),
        snapshot(center: 0.0, uncertainty: 0.01, delay: 0.01, period: 1.0),
        snapshot(center: 0.0, uncertainty: 0.01, delay: 0.01, period: 1.0),
        snapshot(center: 0.5, uncertainty: 0.01, delay: 0.01),
        snapshot(center: 0.5, uncertainty: 0.01, delay: 0.01),
        snapshot(center: 0.5, uncertainty: 0.01, delay: 0.01, period: 1.0),
    ]
    let algoConfig = syncConfig()
    var syncConfig = SynchronizationConfig()
    syncConfig.minimumAgreeingSources = 2

    var result = SourceSelector.select(
        synchronizationConfig: syncConfig,
        syncConfig: algoConfig,
        candidates: candidates
    )
    #expect(result.count == 3)
    #expect(result[0].offset == 0.5)

    syncConfig.minimumAgreeingSources = 3
    result = SourceSelector.select(
        synchronizationConfig: syncConfig,
        syncConfig: algoConfig,
        candidates: candidates
    )
    #expect(result.count == 0)
}
