import NIOCore

/// Encode ``NTSRecord`` to the wire.
///
/// This is a pure conversion of records to bytes on the wire, we do not enforce
/// any particular rules about values and what must be set.
public struct NTSEncoder {

    public static func writePacket(
        _ records: [NTSRecord],
        to buffer: inout ByteBuffer
    ) throws {
        var buffer = buffer
        for record in records {
            switch record {

            case .endOfMessage:
                // Per RFC, End of Message is always critical.
                buffer.writeMultipleIntegers(
                    combinee_crit(true, UInt16(0)),
                    1,
                    endianness: .big
                )
                // If you provide an array out of order with an end of message too soon,
                // this will skip the subsequent records which are not valid.
                return

            case .ntsNPN(let crit, let npn):
                buffer.writeMultipleIntegers(
                    combinee_crit(crit, UInt16(1)),
                    UInt16(npn.count),
                    endianness: .big
                )
            // TODO write each NPN value

            case .ntsError(let crit, let err):
                buffer.writeMultipleIntegers(
                    combinee_crit(crit, UInt16(2)),
                    2,
                    err.rawValue,
                    endianness: .big
                )

            case .ntsWarning(let crit, let warn):
                buffer.writeMultipleIntegers(
                    combinee_crit(crit, UInt16(3)),
                    2,
                    warn,
                    endianness: .big
                )

            case .aeadAlgorithmNegotiation(let crit, let algorithms):
                buffer.writeMultipleIntegers(
                    combinee_crit(crit, UInt16(4)),
                    UInt16(algorithms.count * 2),
                    endianness: .big
                )
            // TODO: Write them out

            case .cookie(let crit, let cookie):
                buffer.writeMultipleIntegers(
                    combinee_crit(crit, UInt16(5)),
                    UInt16(cookie.count),
                    endianness: .big
                )
                buffer.writeBytes(cookie)

            case .serverNegotiation(let crit, let server):
                buffer.writeMultipleIntegers(
                    combinee_crit(crit, UInt16(6)),
                    UInt16(server.count),
                    endianness: .big
                )
                buffer.writeString(server)

            case .portNegotiation(let crit, let port):
                buffer.writeMultipleIntegers(
                    combinee_crit(crit, UInt16(7)),
                    2,
                    port,
                    endianness: .big
                )

            case .ntpv5DraftVersion(let crit, let draftVersion):
                buffer.writeInteger(combinee_crit(crit, UInt16(0x4001)), endianness: .big)
                buffer.writeString(draftVersion)

            case .unknownRecordType(let crit, let type, let payload):
                buffer.writeInteger(combinee_crit(crit, type), endianness: .big)
                buffer.writeBytes(payload)
            }
        }
    }

    private static func combinee_crit(_ crit: Bool, _ type: UInt16) -> UInt16 {
        // The critical field is the left-most bit in the first 16 bits,
        // so by adding 32768 (aka 0x8000) we just flip that bit if it's set.
        crit ? (type + 0x8000) : type
    }

}
