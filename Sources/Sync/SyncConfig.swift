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

import Configuration
import NTP

/// Configuration and limits on how far and fast the clock may be adjusted.
///
/// These are parameters for safety of the system clock, not tuning parameters.
public struct SynchronisationConfig: Sendable {

    /// Minimum number of selected sources required for consensus
    var minimumAgreeingSources: Int = 3

    /// Panic threshold at start up of synchronisation
    var startupStepPanicThreshold = StepThreshold()

    /// Panic threshold for a single adjustment step
    var singleStepPanicThreshold = StepThreshold()

    /// Accumulative panic threshold
    var accumulatedStepPanicThreshold: NTPDuration?

    /// Log and alert when large clock jumps will occur
    var warnOnJump: Bool = true

    /// How long consensus may be lost before it is reported as a fault
    var consensusLossWarning: NTPDuration = NTPDuration(seconds: 2048)

    /// Create a configuration with default settings.
    public init() {}

    /// Create a configuration by reading `synchronisation.*` keys.
    ///
    /// - Parameter config: Reader to take values from, absent keys use default values.
    public init(config: ConfigReader) {
        self.minimumAgreeingSources = config.int(
            forKey: "synchronisation.minimum_agreeing_sources",
            default: SynchronisationConfig.default.minimumAgreeingSources
        )
        self.startupStepPanicThreshold = StepThreshold(
            config: config.scoped(to: "synchronisation.startup_step_panic_threshold")
        )
        self.singleStepPanicThreshold = StepThreshold(
            config: config.scoped(to: "synchronisation.single_step_panic_threshold")
        )
        self.accumulatedStepPanicThreshold = config.double(
            forKey: "synchronisation.accumulated_step_panic_threshold_seconds"
        ).map { NTPDuration(seconds: $0) }
        self.warnOnJump = config.bool(
            forKey: "synchronisation.warn_on_jump",
            default: SynchronisationConfig.default.warnOnJump
        )
        self.consensusLossWarning = NTPDuration(
            seconds: config.double(
                forKey: "synchronisation.consensus_loss_warning_seconds",
                default: SynchronisationConfig.default.consensusLossWarning.toSeconds()
            )
        )
    }

    /// Default configuration requiring at least three agreeing sources, and applying no panic
    /// thresholds.
    public static let `default` = SynchronisationConfig()
}

public struct StepThreshold: Sendable {
    var forward: NTPDuration?
    var backward: NTPDuration?

    public init(config: ConfigReader) {
        self.forward = config.double(forKey: "forward_seconds").map { NTPDuration(seconds: $0) }
        self.backward = config.double(forKey: "backward_seconds").map { NTPDuration(seconds: $0) }
    }

    public init(forward: NTPDuration? = nil, backward: NTPDuration? = nil) {
        self.forward = forward
        self.backward = backward
    }

    /// - Returns: `true` when `change` does not exceed the configured threshold in its
    ///            direction. A `nil` bound means "no limit in that direction".
    public func isWithin(_ change: NTPDuration) -> Bool {
        if change >= 0 {
            return forward.map { change <= $0 } ?? true
        } else {
            return backward.map { change.abs() <= $0 } ?? true
        }
    }
}
