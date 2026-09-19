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

import Clock
import Logging
import NTP
import ServiceLifecycle
import Sync

/// Synchronise with a PPS source
public struct PPSSynchroniser<C: NTPClock, Clk: _Concurrency.Clock>: Service where Clk.Duration == Duration {

    private let source: any PPSSource
    private let controller: KalmanClockController<C>
    private let endpoint: PPSEndpoint
    private let clock: Clk
    private let logger: Logger

    // TODO: To change next with multi-service support
    private let sourceId: ClockId
    private let sourceConfig: SourceConfig

    public init(
        source: any PPSSource,
        controller: KalmanClockController<C>,
        endpoint: PPSEndpoint,
        clock: Clk,
        logger: Logger,
        sourceConfig: SourceConfig = .default
    ) {
        self.source = source
        self.controller = controller
        self.endpoint = endpoint
        self.clock = clock
        self.logger = logger

        self.sourceId = ClockId.next()
        self.sourceConfig = sourceConfig
    }

}

extension PPSSynchroniser {

    /// Lifecycle of the source
    private enum Stage {

        /// Started, nothing observed yet
        case idle

        /// Pulses arriving but not close enough for use
        case pulsing

        /// Feeding measurements
        case armed  // and dangerous

        /// The filter is using them
        case contributing

        /// No pulse within timeout
        case stalled
    }

    public func run() async throws {
        await cancelWhenGracefulShutdown {
            var sourceController = await controller.addPeriodicSource(
                self.sourceId,
                sourceConfig: self.sourceConfig,
                noise: endpoint.measurementNoise
            )
            var nextFetch = self.clock.now
            var nextFeed = self.clock.now
            var nextTimeUpdate: Clk.Instant?
            var lastPulse = self.clock.now

            var lastSeen: UInt32?
            var lastFed: UInt32?

            var stage = Stage.idle
            @discardableResult
            func enter(_ next: Stage, level: Logger.Level = .info) -> Bool {
                guard stage != next else { return false }
                stage = next
                logger.log(level: level, "PPS source \(endpoint.device) in state \(next)")
                return true
            }

            while !Task.isCancelled {
                do {
                    try await self.clock.sleep(until: nextFetch, tolerance: nil)
                    nextFetch = self.clock.now.advanced(by: endpoint.fetchInterval)
                    if let due = nextTimeUpdate, self.clock.now >= due {
                        let update = try await controller.timeUpdate()
                        nextTimeUpdate = Self.deadline(from: update.nextUpdate, clock: self.clock)
                    }

                    // `PPS_FETCH` reports the last pulse captured instead of consuming a queue
                    let pulse = try self.source.fetch()
                    if let pulse, pulse.sequence != lastSeen {
                        lastSeen = pulse.sequence
                        lastPulse = self.clock.now
                        if stage == .idle || stage == .stalled { enter(.pulsing) }
                    } else if self.clock.now >= lastPulse.advanced(by: endpoint.pulseTimeout) {
                        if enter(.stalled, level: .warning) {
                            await controller.sourceUpdate(self.sourceId, usable: false)
                        }
                    }
                    // Feed the current pulse at the rate the filter needs
                    guard self.clock.now >= nextFeed, let pulse, pulse.sequence != lastFed else { continue }
                    lastFed = pulse.sequence
                    let timestamp = Timestamp64.fromTimeSpecToTimestamp64(pulse.time)

                    // Pulses mark a second, but not *which* second, so we rely on a two-way source
                    // (e.g. an NTP source) which has the clock close enough to tell.
                    if stage == .pulsing {
                        guard
                            await controller.isDisciplined(
                                within: endpoint.armingThreshold,
                                at: timestamp
                            )
                        else { continue }
                        enter(.armed)
                    }

                    for steer in await controller.takePendingSteers(self.sourceId) {
                        sourceController.handle(message: steer)
                    }

                    let measurement = OneWayMeasurement.compute(
                        pulse: timestamp,
                        correction: endpoint.correction,
                        rootDispersion: endpoint.rootDispersion,
                        precision: endpoint.precision
                    )

                    // A pulse this late is unlikely from a locked reference. However because the
                    // clock is not at risk due to the filter absorbing half of the difference.
                    // Rejecting it here means guessing a threshold without knowing what the
                    // hardware's nominal distribution looks like.
                    if measurement.offset.abs() > endpoint.armingThreshold {
                        logger.warning(
                            "PPS pulse \(pulse.sequence) is \(measurement.offset.toSeconds() * 1e3)ms from the second boundary"
                        )
                    }
                    if let message = sourceController.handle(measurement: measurement) {
                        if enter(.contributing) {
                            await controller.sourceUpdate(self.sourceId, usable: true)
                        }
                        let update = try await controller.sourceMessage(self.sourceId, message: message)
                        if let deadline = Self.deadline(from: update.nextUpdate, clock: self.clock) {
                            nextTimeUpdate = deadline
                        }
                    } else {
                        logger.debug(
                            """
                            PPS pulse \(pulse.sequence) not absorbed - measurement is \
                            \((timestamp - sourceController.observe().lastUpdate).toSeconds() * 1e3)ms \
                            relative to filter, offset \(measurement.offset.toSeconds() * 1e3)ms
                            """
                        )
                    }
                    let feedSeconds = sourceController.desiredPollInterval().asDuration().toSeconds()
                    nextFeed = self.clock.now.advanced(by: .seconds(feedSeconds))

                } catch is CancellationError {
                    break
                } catch {
                    logger.error("PPS fetch failed: \(error)")
                    if enter(.stalled, level: .warning) {
                        await controller.sourceUpdate(self.sourceId, usable: false)
                    }
                    nextFetch = clock.now.advanced(by: self.sourceConfig.pollRetryInterval)
                }
            }
        }

    }

    // TODO: De-duplicate this as it's repeated
    private static func deadline(from interval: TimeInterval?, clock: Clk) -> Clk.Instant? {
        guard let interval, interval.isFinite, interval > 0 else { return nil }
        return clock.now.advanced(by: .seconds(interval))
    }

}
