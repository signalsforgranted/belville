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
import Clocks
import Logging
import NTP
import Sync
import Testing

@testable import NTPClient

struct SynchroniserTests {

    /// A simplified mock class for handling the interactions between Synchroniser and connectivity
    final class TestQuerier: NTPQuerier, @unchecked Sendable {

        var responses: [Result<NTPClientResponse, any Error>] = []
        private(set) var callCount = 0

        func query(clientCookie: UInt64, version: Int, upgrade: Bool) async throws -> NTPClientResponse {
            defer { callCount += 1 }
            guard !responses.isEmpty else {
                fatalError("TestQuerier called with no configured response(s)!")
            }
            return try responses[min(callCount, responses.count - 1)].get()
        }
    }

    static func cannedResponse() -> NTPClientResponse {
        NTPClientResponse(
            txTimestamp: Clock.TimeSpec(),
            rxTimestamp: Clock.TimeSpec(),
            roundTripDelay: NTPDuration(seconds: 0.01),
            data: NTPPacket.v5Request
        )
    }

    /// Wait until the synchroniser is asleep, otherwise test assertions may be too quick.
    // TODO: Find a better approach that doesn't require spraying calls to this everywhere.
    func untilSleeping() async {
        while (try? await testClock.checkSuspension()) != nil {}
    }

    var logger = Logger(label: "SynchroniserTests")
    let queryier = TestQuerier()
    let testClock = TestClock()
    let sourceConfig = SourceConfig()
    let synchroniser: NTPSynchroniser<QueryOnlyClockTests.TestClock, Clocks.TestClock<Duration>>

    init() async throws {
        self.logger.logLevel = .critical
        let systemClock = QueryOnlyClockTests.TestClock(currentTime: .zero)
        let controller = try KalmanClockController(
            clock: systemClock,
            synchronisationConfig: .default,
            kalmanConfig: KalmanConfig(),
            logger: logger
        )
        try await controller.takeControl()

        self.synchroniser = NTPSynchroniser(
            connection: self.queryier,
            controller: controller,
            options: NTPClientOptions(),
            clock: self.testClock,
            logger: self.logger
        )
    }

    @Test("Successful poll reschedules using the desired poll interval")
    func successfulPollReescheules() async throws {
        queryier.responses = [.success(Self.cannedResponse())]

        let task = Task { try await synchroniser.run() }
        defer { task.cancel() }

        await untilSleeping()
        await testClock.advance(by: .zero)
        await untilSleeping()
        #expect(queryier.callCount == 1)

        let expectInterval = sourceConfig.pollIntervalLimits.min.asDuration().toSeconds()
        await testClock.advance(by: .seconds(expectInterval - 1))
        #expect(queryier.callCount == 1)

        await testClock.advance(by: .seconds(2))
        await untilSleeping()
        #expect(queryier.callCount == 2)
    }

    @Test("Failed poll reschedules using the retry interval")
    func failedPollRescheduled() async throws {
        queryier.responses = [.failure(NTPClientErrors.notEnoughBytes())]

        let task = Task { try await synchroniser.run() }
        defer { task.cancel() }

        // First attempt fails immediately
        await untilSleeping()
        await testClock.advance(by: .zero)
        await untilSleeping()
        #expect(queryier.callCount == 1)

        // Fail as it's just short of interval
        await testClock.advance(by: sourceConfig.pollRetryInterval - .seconds(1))
        #expect(queryier.callCount == 1)

        // Retry
        await testClock.advance(by: .seconds(2))
        await untilSleeping()
        #expect(queryier.callCount == 2)
    }

    @Test("Cancellation breaks the loop cleanly")
    func cancellationCleanBreak() async throws {
        queryier.responses = [.success(Self.cannedResponse())]

        let task: Task<(), any Error> = Task { try await synchroniser.run() }

        await untilSleeping()
        await testClock.advance(by: .zero)
        await untilSleeping()

        #expect(queryier.callCount == 1)

        task.cancel()
        try await task.value
    }
}
