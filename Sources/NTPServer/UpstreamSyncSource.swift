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

/// The state of a synchronisation happening upstream.
///
/// `referenceTimestamp` is when the local controller last updated, or zero if it hasn't yet.
/// `stratum` describes this clock's stratum, or `nil` if there isn't a peer, likewise
/// `referenceId` describes the source.
public typealias UpstreamSnapshot = (
    rootDelay: NTPDuration,
    rootDispersion: NTPDuration,
    leapIndicator: LeapIndicator,
    referenceTimestamp: Timestamp64,
    stratum: UInt8?,
    referenceId: UInt32?
)

public protocol UpstreamSyncSource: Sendable {
    func snapshot(at time: Timestamp64) async -> UpstreamSnapshot
}
