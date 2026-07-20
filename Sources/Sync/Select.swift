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

///
struct SelectConfig {
    var rangeStatisticalWeight: Double = 1.0
    var rangeDelay: Double = 1.0
    var maxUncertainty: Double = 3.0
    var minSources: Int = 3
}

struct Snapshot {
    var index: Int
    // var state: KalmanState
    var wander: Double
    var delay: Double
    var period: Double?

    var offset: Double
    var sourceUncertainty: Double
    var leapIndicator: LeapIndicatorStatus
}

// TODO: Consider extending NTPPacket's LeapIndicator instead
enum LeapIndicatorStatus {
    case normal
    case addSecond
    case subtractSecond
    case unknown

    var isSynchronised: Bool {
        self != .unknown
    }
}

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

        func radius(_ source: SourceSnapshot) -> Double {
            source.offsetUncertainty * kalmanConfig.rangeStatisticalWeight
                + source.delay * kalmanConfig.rangeDelayWeight
        }

        // Candidate sources must be under our uncertainty limit
        // For non-UTC (including leap smeared) sources, the assumption is that
        // all are in the `normal` case and thus true.
        func isCandidate(_ source: SourceSnapshot, radius: Double) -> Bool {
            radius <= kalmanConfig.maximumSourceUncertainty && source.leapIndicator.isSynchronised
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
            return isCandidate(source, radius: r)
                && source.offset - r <= maxTHigh
                && source.offset + r >= maxTLow
        }

    }

}
