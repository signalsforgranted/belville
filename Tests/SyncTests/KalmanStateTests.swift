import Testing

@testable import Sync

@Test func clockId() {
    let c = ClockId(0)
    let t = ClockId.next()
    #expect(t != c)
}
