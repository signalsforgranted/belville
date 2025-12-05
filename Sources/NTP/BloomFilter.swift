/// NTP Bloom Filter
///
/// To prevent synchronisation loops where servers accidentally synchronise
/// from themselves, NTP version 5 introduces a Bloom filter on identifiers,
/// which is exchanged between clients and servers. This Bloom filter uses
/// the
///
/// Take an 120 bit reference, and chop it up into 10, 12 bit pieces. Eacb
/// one represents a "position" in the filter, or in other words, a bitmask.
public struct BloomFilter {
    var filter: [UInt8]
    let size: Int = 512
    // let var refId = [] TODO: Store refid so we can check any other filters

    public init() {  // TODO: Remove this argument, fix it
        filter = [UInt8](repeating: 0, count: self.size)
    }
}

extension BloomFilter {

    /// Add the reference ID to the hash
    ///
    /// - Parameters:
    ///     - refId: [UInt16] with the computed reference identifier
    public mutating func add(_ refId: [UInt16]) {
        //precondition(refId.count == 10)
        for position in refId {
            //precondition(position < 4096)
            let (offset, pos) = self.position(position)
            self.filter[offset] = self.filter[offset] ^ (1 << pos)
        }
    }

    /// Test if a reference ID is contained in the filter.
    ///
    /// - Parameters:
    ///     - refId: [UInt16] with the computed reference identifier
    /// - Returns false is there is no exact match, or true if there is a potential match
    public func contains(_ refId: [UInt16]) -> Bool {
        for position in refId {
            let (offset, pos) = self.position(position)
            if self.filter[offset] == self.filter[offset] ^ (1 << pos) {
                return false
            }
        }
        return true
    }

    // Return two integers - UInt16 with position in the array, UInt8 for bitmask.
    // TODO: Benchmark!
    private func position(_ pos: UInt16) -> (Int, UInt8) {
        let offset = Int(pos / 8)
        let position = UInt8(pos % 8)
        return (offset, position)
    }

}
