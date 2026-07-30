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

public struct SynchronisationConfig: Sendable {
    var minimumAgreeingSources: Int = 3
    var startupStepPanicThreshold = StepThreshold()
    var singleStepPanicThreshold = StepThreshold()
    var accumulatedStepPanicThreshold: NTPDuration?
    var warnOnJump: Bool = true
    public init() {}
    public static let `default` = SynchronisationConfig()
}

public struct StepThreshold: Sendable {
    var forward: NTPDuration?
    var backward: NTPDuration?
    public init(forward: NTPDuration? = nil, backward: NTPDuration? = nil) {
        self.forward = forward
        self.backward = backward
    }

    /// `true` when `change` does not exceed the configured threshold in its
    /// direction. A `nil` bound means "no limit in that direction".
    public func isWithin(_ change: NTPDuration) -> Bool {
        if change >= 0 {
            return forward.map { change <= $0 } ?? true
        } else {
            return backward.map { change.abs() <= $0 } ?? true
        }
    }
}
