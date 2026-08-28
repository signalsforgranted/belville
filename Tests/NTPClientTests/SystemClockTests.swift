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
import Testing

@testable import NTPClient

struct QueryOnlyClockTests {

    // TODO Duplicate in SyncTests as well, can we reuse them?
    final class TestClock: NTPClock, @unchecked Sendable {
        var hasSteered = false
        var isSynchronised = false
        var currentTime: Timestamp64

        init(currentTime: Timestamp64) { self.currentTime = currentTime }

        func now() throws -> Timestamp64 { currentTime }
        func disableNtpAlgorithm() throws {}
        func statusUpdate(_ leap: LeapIndicator) throws {}
        func errorEstimateUpdate(estimatedError: NTPDuration, maximumError: NTPDuration) throws {}
        func getFrequency() throws -> Double { 0 }
        func setFrequency(_ freq: Double) throws -> Timestamp64 {
            hasSteered = true
            return currentTime
        }
        func stepClock(_ offset: NTPDuration) throws -> Timestamp64 {
            hasSteered = true
            return currentTime
        }
        func setSynchronised(_ synchronised: Bool) throws {
            isSynchronised = synchronised
        }
    }

    @Test("now() passes through to the wrapped clock")
    func nowPassesThrough() throws {
        let inner = TestClock(currentTime: Timestamp64(1_277_078_400))
        let qoc = QueryOnlyClock(wrapped: inner)
        #expect(try qoc.now() == Timestamp64(1_277_078_400))
    }

    @Test("setSynchronised() is not passed through to the wrapped clock")
    func setSynchronisedDoesNotPass() throws {
        let inner = TestClock(currentTime: Timestamp64(1_277_078_400))
        let qoc = QueryOnlyClock(wrapped: inner)
        try qoc.setSynchronised(true)
        #expect(!inner.isSynchronised)
    }

}
