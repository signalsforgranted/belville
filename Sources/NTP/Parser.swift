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

// TODO: Could this be replaced by NTPPacket?
/// Common header fields shared across versions
///
/// Header is an internal concept that handles the first octet of all NTP headers, which contains
/// the leap second indicator, the version, and mode. We specify mode as a raw `UInt8` as doing `any
/// NTPMode` with the protocol is discouraged.
public struct NTPHeader {
    public let leapIndicator: LeapIndicator
    public let version: UInt8
    public let mode: UInt8
}

/// Result type of parsing an NTP packet, combining the parsed packet with associated data so that
/// data can be authenticated via NTS if present.
public struct NTPResultPacket<Packet: NTPPacket>: Sendable {

    /// The parsed packet.
    public let packet: Packet

    /// The bytes covered by an NTS authenticator, if the packet contained one.
    ///
    /// This is the packet from its start up to the beginning of the authenticator field,
    /// or `nil` when the packet had no NTS authenticator.
    public let associatedData: [UInt8]?

    public init(packet: Packet, associatedData: [UInt8]?) {
        self.packet = packet
        self.associatedData = associatedData
    }
}

/// Parse an NTP packet
///
/// This struct can be used in two ways:
///
/// If you know that packets are going to always be a specific version, call the parse function that
/// matches the version - either ``parseV4(_:)`` or ``parseV5(_:)``.
///
/// If you do not know what version is incoming, first get the header with ``parseHead(_:)``, look
/// at the version field, and then decide to call either ``parseV4Body(_:header:)`` or
/// ``parseV5Body(_:header:)``.
public struct NTPParser {

    /// Parse the first octet of the packet to confirm the protocol version and other values
    ///
    /// - Parameters:
    ///   - buffer: A byte buffer with exactly one expected packet
    /// - Throws: when parsing fails or the buffer can't be read from
    public static func parseHead(_ buffer: inout ByteBuffer) throws -> NTPHeader {
        var buffer = buffer
        guard let leapVersionMode = buffer.readInteger(endianness: .big, as: UInt8.self) else {
            throw NTPParseErrors.ParseFailure()
        }
        let leapIndicator = LeapIndicator(rawValue: leapVersionMode >> 6)
        let version = (leapVersionMode >> 3) & 0b111
        let mode = leapVersionMode & 0b111

        return NTPHeader(leapIndicator: leapIndicator, version: version, mode: mode)
    }

    /// Convenience function if you want to explicitly parse a full packet known to only be NTPv4.
    ///
    /// - Parameters:
    ///   - buffer: A `ByteBuffer` with the packet(s)
    /// - Returns: A ``NTPv4Packet`` if parsing was successful
    /// - Throws: When the buffer cannot be read, or parsing fails
    public static func parseV4(_ buffer: ByteBuffer) throws -> NTPResultPacket<NTPv4Packet> {
        var buffer = buffer
        let header = try parseHead(&buffer)

        guard buffer.readSlice(length: 1) != nil else {
            throw NTPParseErrors.V4ParseFailure()
        }
        return try parseV4Body(&buffer, header: header)
    }

    /// Parse just the body (minus the Header) of a version 4 packet.
    ///
    /// - Parameters:
    ///   - buffer: A `ByteBuffer` with the packet(s)
    ///   - header: A ``NTPHeader`` set from calling `parseHead()`
    /// - Returns: A ``NTPv4Packet`` if parsing was successful
    /// - Throws: When the buffer cannot be read, or parsing fails
    public static func parseV4Body(_ buffer: inout ByteBuffer, header: NTPHeader) throws -> NTPResultPacket<NTPv4Packet>
    {
        var buffer = buffer
        guard
            let bytesRead = buffer.readMultipleIntegers(
                endianness: .big,
                as: (
                    UInt8,  //  0: stratum
                    Int8,  //   1: poll
                    Int8,  //   2: precision
                    UInt32,  // 3: rootDelay
                    UInt32,  // 4: rootDispersion
                    UInt32,  // 5: Reference ID
                    UInt64, UInt64, UInt64, UInt64  // 6-9: cookies and timestamps
                ).self
            )
        else { throw NTPParseErrors.V4ParseFailure() }
        let (extensions, authOffset) = try parseExtensionFields(buffer: buffer, version: 4)
        var whole = buffer
        whole.moveReaderIndex(to: 0)
        let associatedData = authOffset.flatMap { whole.getBytes(at: 0, length: $0) }
        let packet = NTPv4Packet(
            leapIndicator: header.leapIndicator,
            version: 4,
            mode: NTPv4Mode(rawValue: header.mode),
            stratum: bytesRead.0,
            poll: bytesRead.1,
            precision: bytesRead.2,
            rootDelay: ShortTime(bytesRead.3),
            rootDispersion: ShortTime(bytesRead.4),
            referenceId: bytesRead.5,
            referenceTimestamp: Timestamp64(bytesRead.6),
            originTimestamp: Timestamp64(bytesRead.7),
            receiveTimestamp: Timestamp64(bytesRead.8),
            transmitTimestamp: Timestamp64(bytesRead.9),
            extensions: extensions,
            protectedExtensions: nil
        )
        return NTPResultPacket(packet: packet, associatedData: associatedData)
    }

    /// Convenience method if you want to explicitly parse a full packet known to only be NTPv5.
    ///
    /// - Parameters:
    ///   - buffer: A `ByteBuffer` with the packet(s)
    /// - Returns: A ``NTPv5Packet`` if parsing was successful
    /// - Throws: When the buffer cannot be read, or parsing fails
    public static func parseV5(_ buffer: ByteBuffer) throws -> NTPResultPacket<NTPv5Packet> {
        var buffer = buffer
        let header = try parseHead(&buffer)
        guard buffer.readSlice(length: 1) != nil else {
            throw NTPParseErrors.V5ParseFailure()
        }
        return try parseV5Body(&buffer, header: header)
    }

    /// Parse just the body (minus the Header) of a version 5 packet.
    ///
    /// - Parameters:
    ///   - buffer: A `ByteBuffer` with the packet(s)
    ///   - header: A ``NTPHeader`` set from calling `parseHead()`
    /// - Returns: A ``NTPv5Packet`` if parsing was successful
    /// - Throws: When the buffer cannot be read, or parsing fails
    public static func parseV5Body(_ buffer: inout ByteBuffer, header: NTPHeader) throws -> NTPResultPacket<NTPv5Packet>
    {
        var buffer = buffer
        guard
            let bytesRead = buffer.readMultipleIntegers(
                endianness: .big,
                as: (
                    UInt8,  //  0: stratum
                    Int8,  //   1: poll
                    Int8,  //   2: precision
                    UInt32,  // 3: rootDelay
                    UInt32,  // 4: rootDispersion
                    UInt8,  //  5: timescale
                    UInt8,  //  6: era
                    UInt16,  // 7: flags
                    UInt64, UInt64, UInt64, UInt64  // 8-11: cookies and timestamps
                ).self
            )
        else { throw NTPParseErrors.V5ParseFailure() }
        let (extensions, authOffset) = try parseExtensionFields(buffer: buffer, version: 5)
        var whole = buffer
        whole.moveReaderIndex(to: 0)
        let associatedData = authOffset.flatMap { whole.getBytes(at: 0, length: $0) }
        let packet = NTPv5Packet(
            leapIndicator: header.leapIndicator,
            version: 5,
            mode: NTPv5Mode(rawValue: header.mode),
            stratum: bytesRead.0,
            poll: bytesRead.1,
            precision: bytesRead.2,
            rootDelay: Time32(bytesRead.3),
            rootDispersion: Time32(bytesRead.4),
            timescale: NTPv5Timescale(rawValue: bytesRead.5),
            era: bytesRead.6,
            flags: NTPv5Flags(rawValue: bytesRead.7),
            serverCookie: bytesRead.8,
            clientCookie: bytesRead.9,
            receiveTimestamp: Timestamp64(bytesRead.10),
            transmitTimestamp: Timestamp64(bytesRead.11),
            extensions: extensions,
            protectedExtensions: nil
        )
        return NTPResultPacket(packet: packet, associatedData: associatedData)
    }

    /// Parse extension fields extracted from an NTS authenticator's packet.
    ///
    /// - Parameters:
    ///   - bytes: The plaintext bytes of the extension payload
    ///   - ntpVersion: NTP version of the original packet
    /// - Throws: If the payload is invalid
    /// - Returns: Array with all protected extensions
    public static func parseProtectedExtensionFields(_ bytes: [UInt8], ntpVersion: UInt8 = 4) throws -> [NTPExtension] {
        try parseExtensionFields(buffer: ByteBuffer(bytes: bytes), version: ntpVersion).extensions
    }

    /// Parse out extensions which exist at the end of packet
    ///
    /// - Parameters:
    ///   - buffer: The given ByteBuffer to read from
    ///   - version: NTP version to parse under, as padding rules differ between versions 4 and 5
    /// - Returns: An array containing ``NTPExtension``, as well as the offset of any NTS
    ///            authenticator extension (if present)
    /// - Throws: Either when the buffer can't be read or parsing failed
    private static func parseExtensionFields(
        buffer: ByteBuffer,
        version: UInt8
    ) throws -> (extensions: [NTPExtension], authOffset: Int?) {
        var buffer = buffer
        var extensions: [NTPExtension] = []
        var authOffset: Int? = nil

        while buffer.readableBytes >= 4 {
            let fieldStart = buffer.readerIndex
            guard
                let header = buffer.readMultipleIntegers(
                    endianness: .big,
                    as: (
                        UInt16,  // 0: extension type
                        UInt16  //  1: length, including header itself
                    ).self
                )
            else {
                return (extensions, authOffset)
            }

            // Include the offset if the extension is an NTS Authenticator Extension Field (0x0404),
            // so that the boundary of authenticated content can be returned.
            // TODO: Record extensions.count, as unauthenticated extension fields must be discarded.
            if header.0 == 0x0404 && authOffset == nil {
                authOffset = fieldStart
            }

            if header.1 == 4 {  // Zero-length fields are permitted
                extensions.append(try NTPExtension.from(header.0, 0, to: &buffer))
                continue
            } else if header.1 < 4 {
                throw NTPParseErrors.ExtensionInvalidLength()
            }
            let ext = try NTPExtension.from(header.0, header.1, to: &buffer)
            extensions.append(ext)

            // NTPv5 excludes alignment padding from declared lengths, unlike NTPv4.
            if version == 5 {
                let payloadLength = Int(header.1) - 4
                let padding = (4 - (payloadLength % 4)) % 4
                guard buffer.readableBytes >= padding else { throw NTPParseErrors.ExtensionTruncated() }
                buffer.moveReaderIndex(forwardBy: padding)
            }
        }
        return (extensions, authOffset)
    }
}

public protocol NTPParseError: Error, Equatable {}

public enum NTPParseErrors: Sendable {

    /// Reading the buffer string fails
    public struct ParseFailure: NTPParseError {}

    /// Parsing version 4 packets fail
    public struct V4ParseFailure: NTPParseError {}

    /// Parsing version 5 packets fail
    public struct V5ParseFailure: NTPParseError {}

    /// The extension field length is set to a value too low
    public struct ExtensionInvalidLength: NTPParseError {}

    /// An extension field's padding runs past the end of buffer
    public struct ExtensionTruncated: NTPParseError {}
}
