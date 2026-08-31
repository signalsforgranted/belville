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

    static let expected: [UInt8] = [
        0xa7, 0xea, 0xf9, 0x4f, 0xa7, 0xaa, 0xda, 0x34,
        0x33, 0x9c, 0xf8, 0x31, 0x7f, 0x36, 0x24,
    ]

    @Test("Bloom Filter processes entries")
    func testBloomFilters() throws {
        var filter = BloomFilter()
        try filter.add(Self.expected)
        #expect(try filter.contains(Self.expected) == true, "Adding to the filter works")

        try filter.add(Self.expected)
        #expect(try filter.contains(Self.expected) == true, "Adding is idempotent - we set bits not toggle")

        let empty = BloomFilter()
        #expect(try empty.contains(Self.expected) == false, "Empty filter is actually empty")

        let notExpected: [UInt8] = [
            0x14, 0x4c, 0x9d, 0xef, 0xac, 0x04, 0x96, 0x9c,
            0x7b, 0xfa, 0xd8, 0xef, 0xaa, 0x8e, 0xa1,
        ]
        #expect(try filter.contains(notExpected) == false, "")

        let tooBig = [UInt8](repeating: 1, count: 12)
        #expect(throws: BloomFilterErrors.InvalidReferenceIdRange.self) {
            try filter.contains(tooBig)
        }

        var partial = BloomFilter()
        try partial.add(notExpected)
        #expect(try partial.contains(Array(notExpected.dropLast()) + [Self.expected[0]]) == false)
    }

    @Test("Filter chunks respect the requested range")
    func testFilterChunks() throws {
        var filter = BloomFilter()
        try filter.add(Self.expected)

        #expect(filter.chunk(offset: 0, length: 512)?.count == 512, "The whole filter is one chunk")
        #expect(filter.chunk(offset: 384, length: 128)?.count == 128, "The last of four fragments fits exactly")
        #expect(
            filter.chunk(offset: 0, length: 512)?.contains { $0 != 0 } == true,
            "A populated filter is not all zeroes"
        )

        #expect(filter.chunk(offset: 385, length: 128) == nil, "One octet past the end is refused")
        #expect(filter.chunk(offset: 0, length: 0) == nil, "A zero-length request is refused")
        #expect(filter.chunk(offset: -1, length: 8) == nil, "A negative offset is refused")
    }
}
