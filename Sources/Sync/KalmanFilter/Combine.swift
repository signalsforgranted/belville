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

/// A representation of a source at a given point of measurement.
public struct SourceSnapshot: Equatable, Sendable {
    var index: ClockId
    var state: KalmanState
    var wander: Double
    var delay: Double

    // When set to `nil`, for regular sources
    var period: Double?

    var sourceUncertainty: NTPDuration
    var sourceDelay: NTPDuration
    var leapIndicator: LeapIndicator
    var synchronised: Bool
    var stratum: UInt8
    var lastUpdate: Timestamp64

    var offset: Double { state.offset }
    var offsetUncertainty: Double { state.offsetVariance.squareRoot() }

    public func observe() -> ObservableSourceTimedata {
        ObservableSourceTimedata(
            offset: NTPDuration(seconds: offset),
            uncertainty: NTPDuration(seconds: offsetUncertainty),
            delay: NTPDuration(seconds: delay),
            remoteDelay: sourceDelay,
            remoteUncertainty: sourceUncertainty,
            lastUpdate: lastUpdate
        )
    }
}

struct Combine {
    var estimate: KalmanState
    var sources: [ClockId]
    var delay: NTPDuration
    var leapIndicator: LeapIndicator?
}

/// Majority vote on the leap second indicator across selected sources.
/// A leap mode wins only if at least half of the non-unknown sources
/// agree; otherwise we return `nil`.
func voteLeap(_ selection: [SourceSnapshot]) -> LeapIndicator? {
    var votesNormal = 0
    var votesAddSecond = 0
    var voteSubtractSecond = 0
    var votesUnknown = 0
    for snapshot in selection {
        switch snapshot.leapIndicator {
        case .normal: votesNormal += 1
        case .addSecond: votesAddSecond += 1
        case .subtractSecond: voteSubtractSecond += 1
        case .unknown: votesUnknown += 1
        default:
            votesUnknown += 1
        }
    }

    let decided = selection.count - votesUnknown
    if votesNormal * 2 > decided {
        return .normal
    } else if votesAddSecond * 2 > decided {
        return .addSecond
    } else if voteSubtractSecond * 2 > decided {
        return .subtractSecond
    }
    return nil
}

/// Select the source advertised as the system peer.
///
/// The current peer is kept as long as it's still in use.
///
/// - Parameters:
///   - current: The existing system peer
///   - used: Sources used for the latest combine
///   - excluded: Sources that can't be peer
/// - Returns: The system peer or `nil` if no source is eligible
func systemPeer(current: ClockId?, used: [ClockId], excluded: Set<ClockId>) -> ClockId? {
    if let current, used.contains(current) { return current }
    return used.first { !excluded.contains($0) }
}

/// The stratum to advertise when synchronised to a peer.
///
/// - Parameter peer: Stratum reported by the system peer
/// - Returns: Either one stratum lower (higher number) than the peer, or unsynchronised (16).
func stratum(below peer: UInt8) -> UInt8 {
    (1...14).contains(peer) ? peer + 1 : 16
}

/// Combine all snapshots into a single estimate, or return `nil`.
///
/// - Parameters:
///   - selection: List of snapshotted sources
///   - config: A `KalmanConfig`
/// - Returns: The combined estimate, or `nil` when insufficient sources agree
func combine(selection: [SourceSnapshot], config: KalmanConfig) -> Combine? {
    guard let first = selection.first else { return nil }

    func adjustDispersion(_ snapshot: SourceSnapshot) -> KalmanState {
        config.ignoreServerDispersion
            ? snapshot.state
            : snapshot.state.addServerDispersion(
                snapshot.sourceUncertainty.toSeconds()
            )
    }

    var estimate = adjustDispersion(first)
    var usedSources: [(id: ClockId, determinant: Double)] =
        [(first.index, estimate.uncertainty.determinant())]

    for snapshot in selection.dropFirst() {
        let sourceEstimate = adjustDispersion(snapshot)
        usedSources.append((snapshot.index, sourceEstimate.uncertainty.determinant()))
        estimate = estimate.merging(with: sourceEstimate)
    }
    usedSources.sort { $0.determinant < $1.determinant }
    let minDelay =
        selection
        .map { NTPDuration(seconds: $0.delay) + $0.sourceDelay }
        .min() ?? (NTPDuration(seconds: first.delay) + first.sourceDelay)
    return Combine(
        estimate: estimate,
        sources: usedSources.map(\.id),
        delay: minDelay,
        leapIndicator: voteLeap(selection)
    )
}
