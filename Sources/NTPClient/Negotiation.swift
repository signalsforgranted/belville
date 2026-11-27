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

/// NTP version state for each server.
enum VersionNegotiation: Equatable {
    case v4Only
    case v4(wait: Int)
    case queryV5(misses: Int)
    case v5

    /// Consecutive number of missed NTPv5 requests
    static let maxMisses = 2

    /// Number of requests as NTPv4 without upgrade to send before trying again
    static let backoff = 256

    init(options: NTPClientOptions) {
        self =
            switch (options.supportedVersion, options.versionUpgrade) {
            case (4, true): .v4(wait: 0)
            case (4, false): .v4Only
            default: .v5
            }
    }

    var version: Int {
        switch self {
        case .v5: 5
        case .queryV5(misses: _): 5
        default: 4
        }
    }
    var upgrade: Bool {
        if self == .v4(wait: 0) {
            return true
        } else {
            return false
        }
    }

    /// Iterate to the next state based on the current protocol and response
    ///
    /// - Parameters:
    ///   - state:  Current state
    ///   - reply:  The response from the server
    /// - Returns: The next valid state
    static func next(_ state: Self, reply: NTPPacket?) -> Self {
        switch state {
        case .v4Only, .v5: state
        case .v4(let wait) where wait > 0:
            .v4(wait: wait - 1)
        case .v4:
            if let reply, case .v4(let fields) = reply.version,
                fields.referenceTimestamp == NTPPacket.NTPv4Fields.v5DraftUpgrade
            {
                .queryV5(misses: 0)
            } else {
                state
            }
        case .queryV5(let misses):
            if reply != nil {
                .v5
            } else if misses + 1 >= maxMisses {
                .v4(wait: backoff)
            } else {
                .queryV5(misses: misses + 1)
            }
        }
    }
}
