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

/// Synchroniser is a loop which triggers queries to configured NTP servers.
///
/// Updates the state of the Kalman Filter, and then decide on the next period to poll for an update,
/// before sleeping.
public struct NTPSynchroniser<C: NTPClock, Clk: _Concurrency.Clock>: Service where Clk.Duration == Duration {

    private let connection: any NTPQuerier
    private let processor: NTPClientProcessor
    private let controller: KalmanClockController<C>
    private let clock: Clk
    private let logger: Logger

    // TODO: To change next with multi-service support
    let sourceId: ClockId
    private let sourceConfig: SourceConfig

    public init(
        connection: any NTPQuerier,
        controller: KalmanClockController<C>,
        options: NTPClientOptions,
        clock: Clk,
        logger: Logger,
        sourceConfig: SourceConfig = .default
    ) {
        self.connection = connection
        self.processor = NTPClientProcessor(options)
        self.controller = controller
        self.clock = clock
        self.logger = logger

        self.sourceId = ClockId.next()
        self.sourceConfig = sourceConfig
    }
}

extension NTPSynchroniser {
    public func run() async throws {
        try await cancelWhenGracefulShutdown {

            // Initialise the random number generator for NTPv5 cookies
            var rng = RNG()
            var pollFloor = self.sourceConfig.pollIntervalLimits.min
            var negotiation = VersionNegotiation(options: processor.options)
            var sourceController = await controller.addSource(
                self.sourceId,
                sourceConfig: self.sourceConfig
            )
            var nextPoll = self.clock.now
            var nextTimeUpdate: Clk.Instant?

            while !Task.isCancelled {
                do {
                    let wakeAt = [nextPoll, nextTimeUpdate].compactMap { $0 }.min()!
                    try await self.clock.sleep(until: wakeAt, tolerance: nil)
                    let now = self.clock.now

                    if let due = nextTimeUpdate, now >= due {
                        let update = try await controller.timeUpdate()
                        nextTimeUpdate = Self.deadline(from: update.nextUpdate, clock: self.clock)
                    }

                    if now >= nextPoll {
                        let response: NTPClientResponse
                        do {
                            response = try await connection.query(
                                clientCookie: rng.next(),
                                version: negotiation.version,
                                upgrade: negotiation.upgrade
                            )
                        } catch {
                            negotiation = .next(negotiation, reply: nil)
                            throw error
                        }
                        negotiation = .next(negotiation, reply: response.data)

                        switch KissOfDeath.classify(response.data) {
                        case .stop:
                            let reason =
                                response.data.kissCode.map { ReferenceId.describe($0, stratum: 0) } ?? "poll 127"
                            logger.error("Server requested us to stop polling (\(reason)), removing it as a source")
                            if await controller.removeSource(self.sourceId) == 0 {
                                throw NTPClientErrors.allServersDenied()
                            }
                            try await gracefulShutdown()
                            return
                        case .backoff:
                            logger.warning("Server sent RATE, reducing poll rate")
                            pollFloor = KissOfDeath.backoff(
                                pollFloor,
                                poll: response.data.poll,
                                limits: self.sourceConfig.pollIntervalLimits
                            )
                        case .discard:
                            logger.debug("Server is not providing time, discarding response")
                        case .none:
                            let measurement = processor.internalMeasurement(response)

                            // Steers the controller applied since our last poll moved the clock
                            // underneath this filter, so they must be performed before the new
                            // measurement is included, otherwise this source makes an estimation
                            // against a non-existent clock position.
                            for steer in await controller.takePendingSteers(self.sourceId) {
                                sourceController.handle(message: steer)
                            }
                            if let message = sourceController.handle(measurement: measurement) {
                                await controller.sourceUpdate(self.sourceId, usable: true)
                                let update = try await controller.sourceMessage(self.sourceId, message: message)
                                if let deadline = Self.deadline(from: update.nextUpdate, clock: self.clock) {
                                    nextTimeUpdate = deadline
                                }
                            }
                        }
                        let interval = max(sourceController.desiredPollInterval(), pollFloor)
                        nextPoll = self.clock.now.advanced(by: .seconds(interval.asDuration().toSeconds()))
                    }
                } catch is CancellationError {
                    break
                } catch let error as NTPClientErrors.allServersDenied {
                    throw error
                } catch {
                    logger.error("Poll failed: \(error)")
                    await controller.sourceUpdate(self.sourceId, usable: false)
                    nextPoll = clock.now.advanced(by: self.sourceConfig.pollRetryInterval)
                }
            }
        }

    }

    private static func deadline(from interval: TimeInterval?, clock: Clk) -> Clk.Instant? {
        guard let interval, interval.isFinite, interval > 0 else { return nil }
        return clock.now.advanced(by: .seconds(interval))
    }

}
