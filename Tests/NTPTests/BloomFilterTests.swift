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

import NIOCore
import Testing

@testable import NTP

struct BloomFilterTests {
    @Test("Bloom Filter processes entries")
    func testBloomFilters() throws {
        var filter = BloomFilter()
        let expected: [UInt16] = [
            0xa7e, 0xaf9, 0x4fa, 0x7aa, 0xda3,
            0x433, 0x9cf, 0x831, 0x7f3, 0x624,
        ]
        try filter.add(expected)
        #expect(try filter.contains(expected) == true, "Adding to the filter works")

        try filter.add(expected)
        #expect(try filter.contains(expected) == true, "Adding is idempotent - we set bits not toggle")

        let empty = BloomFilter()
        #expect(try empty.contains(expected) == false, "Empty filter is actually empty")

        let notExpected: [UInt16] = [
            0x144, 0xc9d, 0xefa, 0xc04, 0x969,
            0xc7b, 0xfad, 0x8ef, 0xaa8, 0xea1,
        ]
        #expect(try filter.contains(notExpected) == false, "")

        let tooBig = [UInt16](repeating: 1, count: 12)
        #expect(throws: BloomFilterErrors.InvalidReferenceIdRange.self) {
            try filter.contains(tooBig)
        }

        let outOfRange = [UInt16](repeating: 5002, count: 10)
        #expect(throws: BloomFilterErrors.InvalidReferenceIdSize.self) {
            try filter.contains(outOfRange)
        }

        var partial = BloomFilter()
        try partial.add(notExpected)
        #expect(try partial.contains(Array(notExpected.dropLast()) + [expected[0]]) == false)

    }
}
