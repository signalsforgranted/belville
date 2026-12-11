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
import Sync

/// Kiss o' Death is a signal used by servers to tell clients to reduce or stop polling.
///
/// In NTP version 4 these use the reference ID with a reserved four letter code as the signal;
/// in NTPv5 a combination of poll and stratum values are the signal.
enum KissOfDeath: Equatable {

    /// Not a K-o'-D
    case none

    /// Drop the response but continue polling
    case discard

    /// Drop the response and reduce the polling rate
    case backoff

    /// Stop polling this server
    case stop

    /// NTPv5 poll value which means the server does not want any future requests from the client
    static let neverPoll: Int8 = 127

    static let deny = ReferenceId.encode("DENY")!

    static let restrict = ReferenceId.encode("RSTR")!

    static let rate = ReferenceId.encode("RATE")!

    static func classify(_ packet: NTPPacket) -> Self {
        switch packet.version {
        case .v4:
            switch packet.kissCode {
            case nil: .none
            case deny, restrict: .stop
            case rate: .backoff
            default: .discard
            }
        case .v5:
            if packet.poll == neverPoll {
                .stop
            } else if packet.stratum == 0 {
                .discard
            } else {
                .none
            }
        }
    }

    /// Raise the poll floor after a RATE kiss code.
    static func backoff(_ floor: PollInterval, poll: Int8, limits: PollIntervalLimits) -> PollInterval {
        min(max(floor.inc(limits), PollInterval(exponent: poll)), limits.max)
    }

}
