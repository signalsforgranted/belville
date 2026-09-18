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
            var lastSequence: UInt32?
            var lastPulse = self.clock.now
            var armed = false
            var contributed = false
            var pending: PPSPulse?

            while !Task.isCancelled {
                do {
                    try await self.clock.sleep(until: nextFetch, tolerance: nil)
                    nextFetch = self.clock.now.advanced(by: endpoint.fetchInterval)
                    if let due = nextTimeUpdate, self.clock.now >= due {
                        let update = try await controller.timeUpdate()
                        nextTimeUpdate = Self.deadline(from: update.nextUpdate, clock: self.clock)
                    }

                    // Hold onto a new pulse until the gate opens
                    if let pulse = try self.source.fetch(), pulse.sequence != lastSequence {
                        lastSequence = pulse.sequence
                        lastPulse = self.clock.now
                        pending = pulse
                    } else if self.clock.now >= lastPulse.advanced(by: endpoint.pulseTimeout) {
                        await controller.sourceUpdate(self.sourceId, usable: false)
                        armed = false
                    }
                    // Supply the newest pulse held matching the rate the filter demands
                    guard self.clock.now >= nextFeed, let pulse = pending else { continue }
                    pending = nil
                    let timestamp = Timestamp64.fromTimeSpecToTimestamp64(pulse.time)

                    // Pulses mark a second, but not *which* second, so we rely on a two-way source
                    // (e.g. an NTP source) which has the clock close enough to tell.
                    if !armed {
                        guard
                            await controller.isDisciplined(
                                within: endpoint.armingThreshold,
                                at: timestamp
                            )
                        else { continue }
                        armed = true
                        logger.info("PPS source armed against consensus time!")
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
                        if !contributed {
                            contributed = true
                            logger.info("PPS source contributing to consensus")
                        }
                        await controller.sourceUpdate(self.sourceId, usable: true)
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
                    await controller.sourceUpdate(self.sourceId, usable: false)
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
