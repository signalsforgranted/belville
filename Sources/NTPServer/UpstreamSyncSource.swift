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

public protocol UpstreamSyncSource: Sendable {
    var rootDelay: NTPDuration { get async }
    var leapIndicator: LeapIndicator { get async }
    func rootDispersion(at time: Timestamp64) async -> NTPDuration
}
