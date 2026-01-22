import NIOCore

public struct NTSParser {

    public static func parse(_ buffer: inout ByteBuffer) throws -> [NTSRecord] {
        var buffer = buffer
        var records: [NTSRecord] = []
        while buffer.readableBytes >= 4 {
            guard
                let header = buffer.readMultipleIntegers(
                    endianness: .big,
                    as: (
                        UInt16,
                        UInt16
                    ).self
                )
            else { throw NTSParseErrors.HeaderParseFailure() }

            let critical: Bool = (header.0 & 0x8000) != 0
            let type: UInt16 = header.0 & 0x7FFF

            // Stop if we have received an end of message. Malformed messages which
            // have records after this will be dropped.
            if type == 0 {
                return records
            } else if header.1 == 0 {
                // The only header which should have a length of zero is the end of message.
                throw NTSParseErrors.UnexpectedZeroLengthField()
            }

            let record = match(header.0, header.1, &buffer)

        }
        return records
    }

    private static func match(_ type: UInt16, _ length: UInt16, _ buffer: inout ByteBuffer) -> NTSRecord {
        switch type {
        case 0x4001:
            return .ntpv5DraftVersion(buffer.readString(length: Int(length)) ?? "")
        default:
            // TODO: Check: are we supposed to reject unsupported types?
            return .unknownRecordType(type, [0])
        }
    }

}

public protocol NTSParseError: Error, Equatable {}

public enum NTSParseErrors: Sendable {

    // When the NTS record header could not be parsed
    public struct HeaderParseFailure: NTSParseError {}

    // A record other than End of Message has zero length
    public struct UnexpectedZeroLengthField: NTSParseError {}
}
