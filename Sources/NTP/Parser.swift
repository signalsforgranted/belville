//============================================================================//
// This source file is part of the Belville project.
//
// Copyright 2025- the Belville authors.
// Licensed under Apache License v2.0.
//
// See LICENSE.txt for license information.
//
// SPDX-License-Identifier: Apache-2.0
//============================================================================//

import NIOCore

/// Header is an internal concept that handles the first octet of all NTP headers,
/// which contains the leap second indicator, the version, and mode. We specify mode
/// as a raw UInt8 as doing `any NTPMode` with the protocol is discouraged.
public struct NTPHeader {
    let leapIndicator: LeapIndicator
    let version: UInt8
    let mode: UInt8
}

/// Parse an NTP packet
///
/// There's two ways to use this struct:
///
/// If you know that packets are going to always be a specific version, call the parse function
/// that matches the version - either ``parseV4(_:)`` or ``parseV5(_:)``.
///
/// If you don't know which version is incoming, First get the header with ``parseHead(_:)``,
/// look at the version field, and then decide to call either ``parseV4Body(_:header:)`` or
/// ``parseV5Body(_:header:)``.
public struct NTPParser {

    /// Parse the first octect of the packet to confirm the protocol version and other values
    ///
    /// - Parameters:
    ///     - buffer: A byte buffer with exactly one expected packet
    /// - Throws when parsing fails or the buffer can't be read from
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
    ///     - buffer: A `ByteBuffer` with the packet(s)
    /// - Returns: A ``NTPv4Packet`` if parsing was successful
    /// - Throws: When the buffer cannot be read, or parsing fails
    public static func parseV4(_ buffer: ByteBuffer) throws -> NTPv4Packet {
        var buffer = buffer
        let header = try parseHead(&buffer)
        // I do not understand why the read position of the buffer needs advancing here after, but it does
        buffer.moveReaderIndex(forwardBy: 1)
        return try parseV4Body(&buffer, header: header)
    }

    /// Parse just the body (minus the Header) of a version 4 packet.
    ///
    /// - Parameters:
    ///     - buffer: A `ByteBuffer` with the packet(s)
    ///     - header: A ``NTPHeader`` set from calling `parseHead()`
    /// - Returns: A ``NTPv4Packet`` if parsing was successful
    /// - Throws: When the buffer cannot be read, or parsing fails
    public static func parseV4Body(_ buffer: inout ByteBuffer, header: NTPHeader) throws -> NTPv4Packet {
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
        return NTPv4Packet(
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
            extensions: try parseExtensionFields(buffer: buffer, version: 4),
            protectedExtensions: nil
        )
    }

    /// Convenience method if you want to explicitly parse a full packet known to only be NTPv5.
    ///
    /// - Parameters:
    ///     - buffer: A `ByteBuffer` with the packet(s)
    /// - Returns: A ``NTPv5Packet`` if parsing was successful
    /// - Throws: When the buffer cannot be read, or parsing fails
    public static func parseV5(_ buffer: ByteBuffer) throws -> NTPv5Packet {
        var buffer = buffer
        let header = try parseHead(&buffer)
        buffer.moveReaderIndex(forwardBy: 1)
        return try parseV5Body(&buffer, header: header)
    }

    /// Parse just the body (minus the Header) of a version 5 packet.
    ///
    /// - Parameters:
    ///     - buffer: A `ByteBuffer` with the packet(s)
    ///     - header: A ``NTPHeader`` set from calling `parseHead()
    /// - Returns: A ``NTPv4Packet`` if parsing was successful
    /// - Throws: When the buffer cannot be read, or parsing fails
    public static func parseV5Body(_ buffer: inout ByteBuffer, header: NTPHeader) throws -> NTPv5Packet {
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
        return NTPv5Packet(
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
            extensions: try parseExtensionFields(buffer: buffer, version: 5),
            protectedExtensions: nil
        )
    }

    /// Parse out extensions which exist at the end of packet
    ///
    /// - Parameters:
    ///     - buffer: The given ByteBuffer to read from
    ///     - version: NTP version to parse under, as padding rules differ between versions 4 and 5
    /// - Returns: An array containing ``NTPExtension``
    /// - Throws: Either when the buffer can't be read or parsing failed
    private static func parseExtensionFields(buffer: ByteBuffer, version: UInt8) throws -> [NTPExtension] {
        var buffer = buffer
        var extensions: [NTPExtension] = []
        while buffer.readableBytes >= 4 {
            // Because we have to do the subtraction of the header from length,
            // `ByteBuffer.readLengthPrefixed()` doesn't appear to be an option.
            guard
                let header = buffer.readMultipleIntegers(
                    endianness: .big,
                    as: (
                        UInt16,  // 0: extension type
                        UInt16  //  1: length, including header itself
                    ).self
                )
            else {
                return extensions
            }

            if header.0 == 4 {  // Stop if the length is 0, which is possible
                extensions.append(try NTPExtension.from(header.0, 0, to: &buffer))
                continue
            }
            let ext = try NTPExtension.from(header.0, header.1, to: &buffer)
            extensions.append(ext)

            // NTPv5 excludes alignment padding from declared lengths, unlike NTPv4.
            if version == 5 {
                let payloadLength = Int(header.1) - 4
                let padding = (4 - (payloadLength % 4)) % 4
                buffer.moveReaderIndex(forwardBy: padding)
            }
        }
        return extensions
    }
}

public protocol NTPParseError: Error, Equatable {}

public enum NTPParseErrors: Sendable {

    /// When reading the buffer string fails
    public struct ParseFailure: NTPParseError {}

    /// When parsing version 4 packets fail
    public struct V4ParseFailure: NTPParseError {}

    /// When parsing version 5 packets fail
    public struct V5ParseFailure: NTPParseError {}
}
