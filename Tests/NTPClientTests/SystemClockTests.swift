import NTP
import Sync
import Testing

@testable import NTPClient

struct QueryOnlyClockTests {

    // TODO Duplicate in SyncTests as well, can we reuse them?
    final class TestClock: NTPClock, @unchecked Sendable {
        var hasSteered = false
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
    }

    @Test("now() passes through to the wrapped clock")
    func nowPassesThrough() throws {
        let inner = TestClock(currentTime: Timestamp64(1_277_078_400))
        let qoc = QueryOnlyClock(wrapped: inner)
        #expect(try qoc.now() == Timestamp64(1_277_078_400))
    }

    // TODO: Fill in the rest of the tests

}
