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

/// Select a maximum overlapping set of candidate sources.
///
/// This logic is a port of the implementation from ntpd-rs.
struct SourceSelector {

    private enum BoundType {
        case start
        case end
    }

    private struct Bound {
        var time: Double
        var type: BoundType
    }

    // TODO: Not sure I want to have to send config every time.
    public static func select(
        syncConfig: SynchronisationConfig,
        kalmanConfig: KalmanConfig,
        sources: [SourceSnapshot]
    ) -> [SourceSnapshot] {

        /// Half-width of the interval in which this source's true time is believed to be skewed.
        ///
        /// The first two terms describe how precisely the source has been *observed*;
        /// `sourceUncertainty` is what it says about its own *accuracy*, which `combine` already
        /// honours via `addServerDispersion`. A source admitting to ten milliseconds of dispersion
        /// should present an interval to match, not one built from how tightly its samples cluster.
        func radius(_ source: SourceSnapshot) -> Double {
            source.offsetUncertainty * kalmanConfig.rangeStatisticalWeight
                + source.delay * kalmanConfig.rangeDelayWeight
                + source.sourceUncertainty.toSeconds()
        }

        // Candidate sources must be under our uncertainty limit
        func isCandidate(_ source: SourceSnapshot, radius: Double) -> Bool {
            radius <= kalmanConfig.maximumSourceUncertainty && source.synchronised
        }

        var bounds: [Bound] = []
        for source in sources {
            guard source.period == nil else { continue }
            let r: Double = radius(source)
            guard isCandidate(source, radius: r) else { continue }
            bounds.append(Bound(time: source.offset - r, type: .start))
            bounds.append(Bound(time: source.offset + r, type: .end))
        }

        bounds.sort { $0.time < $1.time }

        var maxLow = 0
        var maxHigh = 0
        var current = 0
        var maxTLow: Double = 0
        var maxTHigh: Double = 0

        for bound in bounds {
            switch bound.type {
            case .start:
                current += 1
                if current > maxLow {
                    maxLow = current
                    maxTLow = bound.time
                }
            case .end:
                if current > maxHigh {
                    maxHigh = current
                    maxTHigh = bound.time
                }
                current -= 1
            }
        }

        // TODO: Should we throw exception instead?
        assert(maxLow == maxHigh, "Inconsistent overlap")

        let max = maxLow
        guard max >= syncConfig.minimumAgreeingSources,
            max * 4 > bounds.count
        else {
            return []
        }
        return sources.filter { source in
            let r = radius(source)
            guard isCandidate(source, radius: r) else { return false }
            guard source.period == nil else {
                let tolerance = kalmanConfig.maximumPeriodicDisagreement
                return source.offset - tolerance <= maxTHigh
                    && source.offset + tolerance >= maxTLow
            }
            return source.offset - r <= maxTHigh
                && source.offset + r >= maxTLow
        }

    }

}
