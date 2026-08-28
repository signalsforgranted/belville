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

import Metrics

enum KalmanMetrics {

    /// How many usable sources were candidates for this update, versus how many of the selection
    /// algorithm actually accepted. If the selected amount sits below
    /// ``SynchronisationConfig.minimumAgreeingSources``, the chance of losing sync is high.
    static let selectionCandidates = Gauge(label: "kalman.selection_candidates")
    static let selectionSelected = Gauge(label: "kalman.selection_selected")

    /// Incremented whenever ``combine(selection:algorithmConfig:)`` returns `nil` — there weren't
    /// enough agreeing sources to produce a combined estimate at all, so the clock wasn't steered
    /// this round.
    static let combineQuorumFailures = Counter(label: "kalman_combine_quorum_failures_total")

    /// Steps should be rare after startup — frequent stepping later means something's wrong (bad
    /// thresholds, a misbehaving source, or a genuinely unstable local oscillator)
    static let clockSteps = Counter(label: "kalman_clock_steps_total")
    static let clockStepSize = Recorder(label: "kalman_clock_step_seconds")

    static let clockSlews = Counter(label: "kalman_clock_slews_total")

    /// The running frequency correction (`KalmanClockController.freqOffset`). A large or steadily
    /// growing magnitude is a real diagnostic about the local oscillator, not necessarily a bug.
    static let clockFreqOffset = Gauge(label: "kalman_clock_freq_offset")

    /// Incremented when `checkOffsetSteer` rejects an offset as too large to step automatically
    /// (``KalmanControllerError .clockStepThresholdExceeded```). Should be essentially never in a
    /// healthy system — every occurrence means the daemon refused to silently apply a suspiciously
    /// large correction.
    static let clockStepThresholdExceeded = Counter(label: "kalman_clock_step_threshold_exceeded_total")

    /// Time from controller startup to `inStartup` clearing (the first accepted combined estimate).
    /// Unusually long convergence means configured sources are slow/unreachable or panic thresholds
    /// are tighter than real network conditions allow.
    static let clockStartupDuration = Timer(label: "kalman_clock_startup_duration_seconds")

    /// How long it has been since the sources had consensus, in seconds
    static let secondsSinceConsensus = Gauge(label: "kalman_seconds_since_consensus")
}
