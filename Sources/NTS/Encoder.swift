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

/// Encode ``NTSRecord`` to the wire.
///
/// This is a pure conversion of records to bytes on the wire, we do not enforce
/// any particular rules about values and what must be set.
public struct NTSEncoder {

    /// Write a packet to the given buffer.
    ///
    /// End of Message **should not** be included, as it'll be included automatically. However if it is
    /// included, data will truncate to prevent invalid structures.
    ///
    /// - Parameters:
    ///   - records: Array of NTSRecords in order
    ///   - buffer: To write data to
    /// - Throws: when values appear invalid or the buffer cannot be written to
    public static func writePacket(
        _ records: [NTSRecord],
        to buffer: inout ByteBuffer
    ) throws {

        var hasEom = false
        var payloadBuffer = ByteBufferAllocator().buffer(capacity: 1024)
        for record in records {
            switch record {

            case .endOfMessage:
                // Per RFC, End of Message is always critical.
                payloadBuffer.writeMultipleIntegers(
                    combine_crit(true, UInt16(0)),
                    UInt16(0),
                    endianness: .big
                )
                // If you provide an array out of order with an end of message too soon,
                // this will skip the subsequent records which are not valid.
                hasEom = true
                break

            case .ntsNPN(let crit, let npn):
                payloadBuffer.writeMultipleIntegers(
                    combine_crit(crit, UInt16(1)),
                    UInt16(npn.count * 2),
                    endianness: .big
                )
                for nextProtocol in npn {
                    payloadBuffer.writeInteger(nextProtocol.rawValue, endianness: .big)
                }
            case .ntsError(let crit, let err):
                payloadBuffer.writeMultipleIntegers(
                    combine_crit(crit, UInt16(2)),
                    UInt16(2),
                    err.rawValue,
                    endianness: .big
                )

            case .ntsWarning(let crit, let warn):
                payloadBuffer.writeMultipleIntegers(
                    combine_crit(crit, UInt16(3)),
                    UInt16(2),
                    warn,
                    endianness: .big
                )

            case .aeadAlgorithmNegotiation(let crit, let algorithms):
                payloadBuffer.writeMultipleIntegers(
                    combine_crit(crit, UInt16(4)),
                    UInt16(algorithms.count * 2),
                    endianness: .big
                )
                for algorithm in algorithms {
                    payloadBuffer.writeInteger(algorithm.rawValue, endianness: .big)
                }

            case .cookie(let crit, let cookie):
                payloadBuffer.writeMultipleIntegers(
                    combine_crit(crit, UInt16(5)),
                    UInt16(cookie.count),
                    endianness: .big
                )
                payloadBuffer.writeBytes(cookie)

            case .serverNegotiation(let crit, let server):
                payloadBuffer.writeMultipleIntegers(
                    combine_crit(crit, UInt16(6)),
                    UInt16(server.utf8.count),
                    endianness: .big
                )
                payloadBuffer.writeString(server)

            case .portNegotiation(let crit, let port):
                payloadBuffer.writeMultipleIntegers(
                    combine_crit(crit, UInt16(7)),
                    UInt16(2),
                    port,
                    endianness: .big
                )

            case .ntpv5DraftVersion(let crit, let draftVersion):
                payloadBuffer.writeMultipleIntegers(
                    combine_crit(crit, UInt16(0x4001)),
                    UInt16(draftVersion.utf8.count),
                    endianness: .big
                )
                payloadBuffer.writeString(draftVersion)

            case .unknownRecordType(let crit, let type, let payload):
                payloadBuffer.writeMultipleIntegers(
                    combine_crit(crit, type),
                    UInt16(payload.count),
                    endianness: .big
                )
                payloadBuffer.writeBytes(payload)
            }
        }

        if !hasEom {
            // Write the End of Message out
            payloadBuffer.writeMultipleIntegers(
                combine_crit(true, UInt16(0)),
                UInt16(0),
                endianness: .big
            )
        }
        buffer.writeBuffer(&payloadBuffer)
    }

    // Combine the critical value with the type, so it can be written to buffer as a UInt16.
    // TODO: Is it a good idea to inline this?
    private static func combine_crit(_ crit: Bool, _ type: UInt16) -> UInt16 {
        // The critical field is the left-most bit in the first 16 bits,
        // so by adding 32768 (aka 0x8000) we just flip that bit if it's set.
        crit ? (type + 0x8000) : type
    }

}
