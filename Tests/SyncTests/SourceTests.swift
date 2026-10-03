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

struct SourceTests {

    func snapshot(
        center: Double,
        uncertainty: Double,
        delay: Double,
        period: Double? = nil,
        sourceUncertainty: Double = 0.01
    )
        -> SourceSnapshot
    {
        SourceSnapshot(
            index: ClockId(0),
            state: KalmanState(
                state: Vector<2>([center, 0.0]),
                uncertainty: Matrix<2, 2>([[sqr(uncertainty), 0], [0, 10e-12]]),
                time: .zero
            ),
            wander: 0,
            delay: delay,
            period: period,
            sourceUncertainty: NTPDuration(seconds: sourceUncertainty),
            sourceDelay: NTPDuration(seconds: 0.01),
            leapIndicator: .normal,
            synchronised: true,
            stratum: 1,
            lastUpdate: .zero
        )
    }

    func kalmanConfiguration(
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
        let sources = [
            snapshot(center: 0.0, uncertainty: 0.1, delay: 0.1),
            snapshot(center: 0.0, uncertainty: 0.1, delay: 0.1),
            snapshot(center: 0.0, uncertainty: 0.1, delay: 0.1),
            snapshot(center: 0.5, uncertainty: 0.1, delay: 0.1),
            snapshot(center: 0.5, uncertainty: 0.1, delay: 0.1),
        ]
        let kalmanConfig = kalmanConfiguration(
            maximumSourceUncertainty: 3.0,
            rangeStatisticalWeight: 1.0,
            rangeDelayWeight: 1.0
        )

        var syncConfig = SynchronisationConfig()
        syncConfig.minimumAgreeingSources = 3
        #expect(
            SourceSelector.select(
                syncConfig: syncConfig,
                kalmanConfig: kalmanConfig,
                sources: sources
            ).count
                == 3
        )

        syncConfig.minimumAgreeingSources = 4
        #expect(
            SourceSelector.select(
                syncConfig: syncConfig,
                kalmanConfig: kalmanConfig,
                sources: sources
            ).count
                == 0
        )
    }

    @Test("overlap requires both statistical and delay-based error to be considered")
    func weighing() {
        // There only is sufficient overlap in this set when both
        // statistical and delay based errors are considered.
        let sources = [
            snapshot(center: 0.0, uncertainty: 0.01, delay: 0.09),
            snapshot(center: 0.0, uncertainty: 0.09, delay: 0.01),
            snapshot(center: 0.05, uncertainty: 0.01, delay: 0.09),
            snapshot(center: 0.05, uncertainty: 0.09, delay: 0.01),
        ]
        var syncConfig = SynchronisationConfig()
        syncConfig.minimumAgreeingSources = 4

        var kalmanConfig = kalmanConfiguration(
            maximumSourceUncertainty: 1.0,
            rangeStatisticalWeight: 1.0,
            rangeDelayWeight: 0.0
        )
        #expect(
            SourceSelector.select(
                syncConfig: syncConfig,
                kalmanConfig: kalmanConfig,
                sources: sources
            ).count == 0
        )

        kalmanConfig = kalmanConfiguration(
            maximumSourceUncertainty: 1.0,
            rangeStatisticalWeight: 0.0,
            rangeDelayWeight: 1.0
        )
        #expect(
            SourceSelector.select(
                syncConfig: syncConfig,
                kalmanConfig: kalmanConfig,
                sources: sources
            ).count == 0
        )

        kalmanConfig = kalmanConfiguration(
            maximumSourceUncertainty: 1.0,
            rangeStatisticalWeight: 1.0,
            rangeDelayWeight: 1.0
        )
        #expect(
            SourceSelector.select(
                syncConfig: syncConfig,
                kalmanConfig: kalmanConfig,
                sources: sources
            ).count == 4
        )
    }

    @Test("sources are rejected as the uncertainty bound tightens")
    func rejection() {
        let sources = [
            snapshot(center: 0.0, uncertainty: 1.0, delay: 1.0),
            snapshot(center: 0.0, uncertainty: 0.1, delay: 0.1),
            snapshot(center: 0.0, uncertainty: 0.01, delay: 0.01),
        ]
        var syncConfig = SynchronisationConfig()
        syncConfig.minimumAgreeingSources = 1

        var kalmanConfig = kalmanConfiguration(
            maximumSourceUncertainty: 3.0,
            rangeStatisticalWeight: 1.0,
            rangeDelayWeight: 1.0
        )
        #expect(
            SourceSelector.select(
                syncConfig: syncConfig,
                kalmanConfig: kalmanConfig,
                sources: sources
            ).count == 3
        )

        kalmanConfig = kalmanConfiguration(
            maximumSourceUncertainty: 0.3,
            rangeStatisticalWeight: 1.0,
            rangeDelayWeight: 1.0
        )
        #expect(
            SourceSelector.select(
                syncConfig: syncConfig,
                kalmanConfig: kalmanConfig,
                sources: sources
            ).count == 2
        )

        kalmanConfig = kalmanConfiguration(
            maximumSourceUncertainty: 0.03,
            rangeStatisticalWeight: 1.0,
            rangeDelayWeight: 1.0
        )
        #expect(
            SourceSelector.select(
                syncConfig: syncConfig,
                kalmanConfig: kalmanConfig,
                sources: sources
            ).count == 1
        )

        kalmanConfig = kalmanConfiguration(
            maximumSourceUncertainty: 0.003,
            rangeStatisticalWeight: 1.0,
            rangeDelayWeight: 1.0
        )
        #expect(
            SourceSelector.select(
                syncConfig: syncConfig,
                kalmanConfig: kalmanConfig,
                sources: sources
            ).count == 0
        )
    }

    @Test("a tie between disjoint groups selects no group")
    func tie() {
        let sources = [
            snapshot(center: 0.0, uncertainty: 0.1, delay: 0.1),
            snapshot(center: 0.0, uncertainty: 0.1, delay: 0.1),
            snapshot(center: 0.5, uncertainty: 0.1, delay: 0.1),
            snapshot(center: 0.5, uncertainty: 0.1, delay: 0.1),
        ]
        let kalmanConfig = kalmanConfiguration(
            maximumSourceUncertainty: 3.0,
            rangeStatisticalWeight: 1.0,
            rangeDelayWeight: 1.0
        )
        var syncConfig = SynchronisationConfig()
        syncConfig.minimumAgreeingSources = 1

        #expect(
            SourceSelector.select(
                syncConfig: syncConfig,
                kalmanConfig: kalmanConfig,
                sources: sources
            ).count == 0
        )
    }

    @Test("periodic sources don't get a vote on the correct time")
    func periodicIsIgnored() {
        let sources = [
            snapshot(center: 0.0, uncertainty: 0.01, delay: 0.01),
            snapshot(center: 0.0, uncertainty: 0.01, delay: 0.01, period: 1.0),
            snapshot(center: 0.0, uncertainty: 0.01, delay: 0.01, period: 1.0),
            snapshot(center: 0.0, uncertainty: 0.01, delay: 0.01, period: 1.0),
            snapshot(center: 0.5, uncertainty: 0.01, delay: 0.01),
            snapshot(center: 0.5, uncertainty: 0.01, delay: 0.01),
            snapshot(center: 0.5, uncertainty: 0.01, delay: 0.01, period: 1.0),
        ]
        let kalmanConfig = KalmanConfig()
        var syncConfig = SynchronisationConfig()
        syncConfig.minimumAgreeingSources = 2

        var result = SourceSelector.select(
            syncConfig: syncConfig,
            kalmanConfig: kalmanConfig,
            sources: sources
        )
        #expect(result.count == 3)
        #expect(result[0].offset == 0.5)

        syncConfig.minimumAgreeingSources = 3
        result = SourceSelector.select(
            syncConfig: syncConfig,
            kalmanConfig: kalmanConfig,
            sources: sources
        )
        #expect(result.count == 0)
    }

    @Test("a source's advertised dispersion widens the interval it presents")
    func advertisedDispersionWidensRadius() {
        // Statistically tight sources 40ms apart. They only agree once each admits to the
        // dispersion it advertises, which `combine` already accounts for.
        func sources(dispersion: Double) -> [SourceSnapshot] {
            [
                snapshot(center: 0.0, uncertainty: 0.001, delay: 0.001, sourceUncertainty: dispersion),
                snapshot(center: 0.0, uncertainty: 0.001, delay: 0.001, sourceUncertainty: dispersion),
                snapshot(center: 0.04, uncertainty: 0.001, delay: 0.001, sourceUncertainty: dispersion),
            ]
        }
        var syncConfig = SynchronisationConfig()
        syncConfig.minimumAgreeingSources = 3

        #expect(
            SourceSelector.select(
                syncConfig: syncConfig,
                kalmanConfig: KalmanConfig(),
                sources: sources(dispersion: 0.001)
            ).isEmpty
        )
        #expect(
            SourceSelector.select(
                syncConfig: syncConfig,
                kalmanConfig: KalmanConfig(),
                sources: sources(dispersion: 0.05)
            ).count == 3
        )
    }

    @Test("a periodic source is judged on its agreement tolerance, not its own radius")
    func periodicUsesTolerance() {
        func sources(periodicCenter: Double) -> [SourceSnapshot] {
            [
                snapshot(center: 0.0, uncertainty: 0.0005, delay: 0.0005, sourceUncertainty: 0.0),
                snapshot(center: 0.0, uncertainty: 0.0005, delay: 0.0005, sourceUncertainty: 0.0),
                snapshot(
                    center: periodicCenter,
                    uncertainty: 1e-6,
                    delay: 1e-6,
                    period: 1.0,
                    sourceUncertainty: 0.0
                ),
            ]
        }
        var syncConfig = SynchronisationConfig()
        syncConfig.minimumAgreeingSources = 2
        var kalmanConfig = KalmanConfig()
        kalmanConfig.maximumPeriodicDisagreement = 0.05

        // 20ms out: far beyond its own microsecond radius, well inside the tolerance.
        #expect(
            SourceSelector.select(
                syncConfig: syncConfig,
                kalmanConfig: kalmanConfig,
                sources: sources(periodicCenter: 0.02)
            ).count == 3
        )
        // 80ms out: past the tolerance, so it drops while the two-way pair still agree.
        #expect(
            SourceSelector.select(
                syncConfig: syncConfig,
                kalmanConfig: kalmanConfig,
                sources: sources(periodicCenter: 0.08)
            ).count == 2
        )
    }

}
