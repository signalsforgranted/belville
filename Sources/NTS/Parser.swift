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

public struct NTSParser {

    /// Parse an NTS message
    ///
    public static func parse(_ buffer: ByteBuffer) throws -> [NTSRecord] {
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
            }

            let record: NTSRecord = try match(critical, type, header.1, &buffer)
            records.append(record)
        }
        // If we are here, it means we did not receive an "end of message" record,
        // indicating the message was incomplete and possibly truncated.
        throw NTSParseErrors.IncompleteMessage()
    }

    /// As we loop through an NTS message, attempt to match each record with a known type.
    ///
    /// - Parameters:
    ///   - crit: The critical flag
    ///   - type: NTS record type
    ///   - length: Length in bytes, not including the header
    ///   - buffer: ByteBuffer to read data from
    /// - Returns: An ``NTSRecord``, with `.unknownRecordType` type set if the type cannot be identified
    /// - Throws: If the record cannot be parsed correctly
    private static func match(
        _ crit: Bool,
        _ type: UInt16,
        _ length: UInt16,
        _ buffer: inout ByteBuffer
    ) throws -> NTSRecord {
        switch type {

        // "0" type packets, otherwise known as "End of Message" are not handled here since
        // they indicate the end, and thus, no further work is required.

        case 1:  // Next Protocol Negotiation
            var protocols: [NTSNPN] = []
            // Payload comprises of a sequence of 16 bit (2 byte) code points.
            guard length % 2 == 0 else {
                throw NTSParseErrors.InvalidPayloadSize()
            }
            for _ in 0..<(length / 2) {
                guard let npn = buffer.readInteger(endianness: .big, as: UInt16.self) else {
                    throw NTSParseErrors.InvalidPayloadSize()
                }
                if let proto = NTSNPN(rawValue: npn) {
                    protocols.append(proto)
                }
            }
            return .ntsNPN(crit, protocols)
        case 2:  // Error
            if length != 2 {
                throw NTSParseErrors.InvalidErrorCode()
            }
            // TODO: Refactor
            if let ntsError = buffer.readInteger(endianness: .big, as: UInt16.self) {
                guard let err = NTSError(rawValue: ntsError) else {
                    throw NTSParseErrors.InvalidErrorCode()
                }
                return .ntsError(crit, err)
            }

        case 3:  // Warning
            guard length == 2, let warning = buffer.readInteger(endianness: .big, as: UInt16.self) else {
                throw NTSParseErrors.InvalidWarning()
            }
            return .ntsWarning(crit, warning)
        case 4:  // AEAD Negotiation
            var algorithms: [AEADNegotiationAlgorithm] = []
            guard length % 2 == 0 else {
                throw NTSParseErrors.InvalidPayloadSize()
            }
            for _ in 0..<(length / 2) {
                guard let aead = buffer.readInteger(endianness: .big, as: UInt16.self) else {
                    throw NTSParseErrors.InvalidPayloadSize()
                }
                if let algorithm = AEADNegotiationAlgorithm(rawValue: aead) {
                    algorithms.append(algorithm)
                }
            }
            return .aeadAlgorithmNegotiation(crit, algorithms)
        case 5:  // Cookie
            guard let cookie = buffer.readBytes(length: Int(length)) else {
                throw NTSParseErrors.InvalidPayloadSize()
            }
            return .cookie(crit, cookie)
        case 6:  // Server negotiation
            // Reject all non-ASCII characters as they are not permitted
            guard let bytes = buffer.readBytes(length: Int(length)), bytes.allSatisfy({ $0 < 0x80 }) else {
                throw NTSParseErrors.ServerNegotiationParseFailure()
            }
            return .serverNegotiation(crit, String(decoding: bytes, as: UTF8.self))
        case 7:  // Server port
            guard length == 2, let port: UInt16 = buffer.readInteger(endianness: .big) else {
                throw NTSParseErrors.PortParseFailure()
            }
            return .portNegotiation(crit, port)
        case 0x4001:  // NTPv5 Draft Version
            guard let bytes = buffer.readBytes(length: Int(length)), bytes.allSatisfy({ $0 < 0x80 }) else {
                throw NTSParseErrors.DraftVersionParseFailure()
            }
            return .ntpv5DraftVersion(crit, String(decoding: bytes, as: UTF8.self))
        default:  // Unknown type
            guard let unknownPayload = buffer.readBytes(length: Int(length)) else {
                throw NTSParseErrors.InvalidPayloadSize()
            }
            return .unknownRecordType(crit, type, unknownPayload)
        }

        return .unknownRecordType(crit, type, [])
    }

}

public protocol NTSParseError: Error, Equatable {}

public enum NTSParseErrors: Sendable {

    /// When the NTS record header could not be parsed
    public struct HeaderParseFailure: NTSParseError {}

    /// Port number couldn't be parsed
    public struct PortParseFailure: NTSParseError {}

    /// The Server Negotiation payload does not parse as a String
    public struct ServerNegotiationParseFailure: NTSParseError {}

    /// The NTPv5 Draft Version payload does not parse to a String
    public struct DraftVersionParseFailure: NTSParseError {}

    /// Length of the record is too small
    public struct InvalidPayloadSize: NTSParseError {}

    /// A Next Protocol Negotiation value we don't (yet?) know.
    public struct UnsupportedNPN: NTSParseError {}

    /// Either the error code was unknown, or an implementation attempted to include something else
    public struct InvalidErrorCode: NTSParseError {}

    /// The warning was something other than an 16 bit integer.
    public struct InvalidWarning: NTSParseError {}

    /// When no end of message is included
    public struct IncompleteMessage: NTSParseError {}
}
