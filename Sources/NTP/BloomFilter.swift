/// NTP Bloom Filter
///
///
public struct BloomFilter {
    var filter: [UInt8]
    let size: Int = 512

    public init(_ size: Int) {  // TODO: Remove this argument, fix it
        filter = [UInt8](repeating: 0, count: size)
    }
}

extension BloomFilter {

    /// Add the reference ID to the hash
    ///
    /// - Parameters:
    ///     - refId: [UInt16] with the computed reference identifier
    public mutating func add(_ refId: [UInt16]) {
        precondition(refId.count == 10)

        for position in refId {
            precondition(position < 4096)
            
        }
    }

    public func contains(_ refId: [UInt16]) -> Bool {
        false
    }

    // Return two integers - UInt16 with position in the array, UInt8 for bitmask.
    private func position(_ pos: UInt16) -> (UInt16, UInt8) {
        let offset = UInt16(pos / 8)
        let position = UInt8(pos % 8)
        return (offset, 0)
    }

}
