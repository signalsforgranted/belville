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

/// NTP Bloom Filter
///
/// To prevent synchronisation loops where servers accidentally synchronise from themselves, NTP
/// version 5 introduces a Bloom filter on reference identifiers, which is exchanged between clients
/// and servers. Clients receiving filters from servers will check for their own reference ID in the
/// filter, servers will transmit their upstream filters also with their reference ID included.
///
/// All identifiers are boiled down to 120 bits in length. For servers that support version 5 only
/// and synchronise from other NTP servers, this value is a random value. For other sources, it's
/// the first 120 bits of the MD5 of the reference ID value - this can come from one defined in the
/// IANA registry (e.g. "GPS"), or the IP address or hostname of the server if it's an older version
/// of NTP.
///
/// False positives are possible and grow with the number of identifiers in the filter -
/// approximately 1e-12 with 26 identifiers, and 1e-6 with 118. By the nature of Bloom filters false
/// negatives can't occur, though a newly added identifier takes time to propagate through a chain
/// of clients, during which a temporary loop may go undetected.
///
/// - Note: As NTPv5 is still in design, there are ongoing discussions about the inclusion of this
///         filter. This method may be removed or the specifications of it changed in the immediate
///         future.
/// - SeeAlso:
///     - ``ReferenceID``
///     - [Wikipedia: Bloom filter](https://en.wikipedia.org/wiki/Bloom_filter)
public struct BloomFilter: Sendable {
    /// The Bloom filter
    var filter: [UInt8]

    /// Size constant - 4096 / 8 = 512
    let size: Int = 512
    // let var refId = [] TODO: Store refid so we can check any other filters

    /// Create an empty filter.
    public init() {
        filter = [UInt8](repeating: 0, count: self.size)
    }
}

extension BloomFilter {

    /// Add the reference ID to the filter.
    ///
    /// - Parameter refId: Reference ID with computed value
    /// - Throws: when values in the reference ID are invalid
    public mutating func add(_ refId: [UInt8]) throws {
        for position in try Self.split(refId) {
            let (offset, pos) = self.position(position)
            self.filter[offset] |= (1 << pos)
        }
    }

    /// Test if a reference ID is contained in the filter.
    ///
    /// - Parameter refId: Reference ID
    /// - Returns: `false` if the identifier is definitely absent, `true` if it may be present.
    /// - Throws: when values in the reference ID are invalid
    public func contains(_ refId: [UInt8]) throws -> Bool {
        for position in try Self.split(refId) {
            let (offset, pos) = self.position(position)
            if self.filter[offset] & (1 << pos) == 0 { return false }
        }
        return true
    }

    /// Return a slice of the filter to use in a response for a reference ID request.
    ///
    /// - Parameters:
    ///   - offset: Offset into the filter, as given in the request
    ///   - length: Number of bytes requested
    /// - Returns: The requested slice or `nil` when out of range
    public func chunk(offset: Int, length: Int) -> [UInt8]? {
        guard length > 0, offset >= 0, offset <= self.size - length else { return nil }
        return Array(self.filter[offset..<(offset + length)])
    }

    // Return the byte offset into the filter, and the bit index within that byte.
    private func position(_ pos: UInt16) -> (Int, UInt8) {
        let offset = Int(pos / 8)
        let position = UInt8(pos % 8)
        return (offset, position)
    }

    /// Split a 120-bit reference ID as 15 element 8-bit values into 10 12-bit values.
    /// - Throws: If the size of `refId` is not 15 (120 bits)
    static func split(_ refId: [UInt8]) throws -> [UInt16] {
        guard refId.count == 15 else { throw BloomFilterErrors.InvalidReferenceIdRange() }
        var positions: [UInt16] = []
        positions.reserveCapacity(10)
        for group in stride(from: 0, to: 15, by: 3) {
            positions.append(UInt16(refId[group]) << 4 | UInt16(refId[group + 1] >> 4))
            positions.append(UInt16(refId[group + 1] & 0x0f) << 8 | UInt16(refId[group + 2]))
        }
        return positions
    }

}

public protocol BloomFilterError: Error, Equatable {}

/// All errors in handling Bloom filter and reference ID interactions
public enum BloomFilterErrors: Sendable {
    /// The array containing reference ID information is not exactly 15 elements long
    public struct InvalidReferenceIdRange: BloomFilterError {}
}
