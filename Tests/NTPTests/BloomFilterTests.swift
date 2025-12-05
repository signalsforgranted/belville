import NIOCore
import Testing

@testable import NTP

@Test func testBloomFilters() throws {
    var filter = BloomFilter()
    let expected: [UInt16] = [
        0xa7e, 0xaf9, 0x4fa, 0x7aa, 0xda3,
        0x433, 0x9cf, 0x831, 0x7f3, 0x624,
    ]
    filter.add(expected)
    #expect(filter.contains(expected) == true)
    let notExpected: [UInt16] = [
        0x144, 0xc9d, 0xefa, 0xc04, 0x969,
        0xc7b, 0xfad, 0x8ef, 0xaa8, 0xea1
    ]
    #expect(filter.contains(notExpected) == true)
}
