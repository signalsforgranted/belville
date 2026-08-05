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

import Clock
import Logging
import NTP
import ServiceLifecycle
import Sync

public struct NTPSynchroniser<C: NTPClock>: Service {

    private let connection: NTPConnection
    private let processor: NTPClientProcessor
    private let controller: KalmanClockController<C>
    private let logger: Logger

    // TODO: To change next with multi-service support
    private let sourceId: ClockId
    private let sourceConfig: SourceConfig

    public init(
        connection: NTPConnection,
        controller: KalmanClockController<C>,
        logger: Logger,
        sourceConfig: SourceConfig = .default
    ) {
        self.connection = connection
        self.processor = connection.processor
        self.controller = controller
        self.logger = logger

        self.sourceId = ClockId.next()
        self.sourceConfig = sourceConfig
    }
}

/// Synchroniser is a loop which triggers queries to configured NTP servers, updates the state of the Kalman Filter,
/// and then decides on the next period to poll for an update, before sleeping.
extension NTPSynchroniser {
    public func run() async throws {
        await cancelWhenGracefulShutdown {

            // Initialise the random number generator for NTPv5 cookies
            var rng = RNG()
            var sourceController = await controller.addSource(
                self.sourceId,
                sourceConfig: self.sourceConfig
            )

            let clock = ContinuousClock()
            var nextPoll = clock.now
            var nextTimeUpdate: ContinuousClock.Instant?

            while !Task.isCancelled {
                do {
                    let wakeAt = [nextPoll, nextTimeUpdate].compactMap { $0 }.min()!
                    try await clock.sleep(until: wakeAt)
                    let now = clock.now

                    if let due = nextTimeUpdate, now >= due {
                        let update = try await controller.timeUpdate()
                        nextTimeUpdate = Self.deadline(from: update.nextUpdate, clock: clock)
                    }

                    if now >= nextPoll {
                        let response = try await connection.query(clientCookie: rng.next())
                        let measurement = processor.internalMeasurement(response)
                        if let message = sourceController.handle(measurement: measurement) {
                            let update = try await controller.sourceMessage(self.sourceId, message: message)
                            if let deadline = Self.deadline(from: update.nextUpdate, clock: clock) {
                                nextTimeUpdate = deadline
                            }
                        }
                        let pollSeconds = sourceController.desiredPollInterval().asDuration().toSeconds()
                        nextPoll = clock.now.advanced(by: .seconds(pollSeconds))
                    }
                } catch is CancellationError {
                    break
                } catch {
                    logger.error("Poll failed: \(error)")
                    nextPoll = clock.now.advanced(by: self.sourceConfig.pollRetryInterval)
                }
            }
        }

    }

    private static func deadline(from interval: TimeInterval?, clock: ContinuousClock) -> ContinuousClock.Instant? {
        guard let interval, interval.isFinite, interval > 0 else { return nil }
        return clock.now.advanced(by: .seconds(interval))
    }

}
