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

/// Result type of parsing an NTP packet, combining the parsed packet with associated data so that
/// data can be authenticated via NTS if present.
public struct NTPResultPacket: Sendable {

    /// The parsed packet.
    public let packet: NTPPacket

    /// The bytes covered by an NTS authenticator, if the packet contained one.
    ///
    /// This is the packet from its start up to the beginning of the authenticator field,
    /// or `nil` when the packet had no NTS authenticator.
    public let associatedData: [UInt8]?

    /// Extensions decrypted from the NTS authenticator's encrypted payload
    public let protectedExtensions: [NTPExtension]?

    public init(packet: NTPPacket, associatedData: [UInt8]?, protectedExtensions: [NTPExtension]? = nil) {
        self.packet = packet
        self.associatedData = associatedData
        self.protectedExtensions = protectedExtensions
    }
}

/// Parse a NTP message.
public struct NTPParser {

    /// Parse a full NTP message of any version we support.
    ///
    /// - Parameter buffer: A buffer positioned at the start of a single NTP message.
    /// - Throws: If the message is truncated, malformed, or an unsupported version.
    /// - Returns: The parsed message, with the data an NTS authenticator covers, if present.
    public static func parse(_ buffer: ByteBuffer) throws -> NTPResultPacket {
        var reader = buffer
        let packetStart = buffer.readerIndex

        guard
            let header = reader.readMultipleIntegers(
                endianness: .big,
                as: (
                    UInt8,  // 0: Leap Second Indicator, NTP Version, Mode
                    UInt8,  // 1: Stratum
                    Int8,  // 2: Poll
                    Int8,  // 3: Precision
                ).self
            )
        else {
            throw NTPParseErrors.ParseFailure()
        }

        // In all NTP versions, the first octet is made up of three values:
        //    ┌──── Leap Indicator (2 bits)
        //    │ ┌─── Version Number (3 bits)
        //    │ │  ┌─ Mode (3 bits)
        //   ┌┤┌┴┐┌┴┐
        // 0b00101100 (Example: No leap second, version 5, request)
        let leapIndicator = LeapIndicator(rawValue: header.0 >> 6)
        let wireVersion = (header.0 >> 3) & 0b111
        let mode = header.0 & 0b111

        let versionPayload: NTPPacket.NTPVersion =
            switch wireVersion {
            case 4: try parseV4Fields(&reader, mode: mode)
            case 5: try parseV5Fields(&reader, mode: mode)
            default: throw NTPParseErrors.UnsupportedVersion(version: wireVersion)
            }

        guard
            let timestamps = reader.readMultipleIntegers(
                endianness: .big,
                as: (
                    UInt64,  // 0: Receive Timestamp
                    UInt64  // 1: Transmit Timestamp
                ).self
            )
        else {
            throw NTPParseErrors.ParseFailure()
        }

        let (extensions, authOffset) = try parseExtensionFields(buffer: reader, version: wireVersion)
        // The original buffer has to be used as `reader` has moved passed the bytes we need.
        let associatedData = authOffset.flatMap { buffer.getBytes(at: packetStart, length: $0 - packetStart) }

        return NTPResultPacket(
            packet: NTPPacket(
                leapIndicator: leapIndicator,
                version: versionPayload,
                stratum: header.1,
                poll: header.2,
                precision: header.3,
                receiveTimestamp: Timestamp64(timestamps.0),
                transmitTimestamp: Timestamp64(timestamps.1),
                extensions: extensions,
            ),
            associatedData: associatedData
        )
    }

    private static func parseV4Fields(_ buffer: inout ByteBuffer, mode: UInt8) throws -> NTPPacket.NTPVersion {
        guard
            let fields = buffer.readMultipleIntegers(
                endianness: .big,
                as: (
                    UInt32,  // 0: Root Delay
                    UInt32,  // 1: Root Dispersion
                    UInt32,  // 2: Reference Identifier
                    UInt64,  // 3: Reference Timestamp
                    UInt64  // 4: Origin Timestamp
                ).self
            )
        else {
            throw NTPParseErrors.V4ParseFailure()
        }
        return .v4(
            NTPPacket.NTPv4Fields(
                mode: NTPv4Mode(rawValue: mode),
                rootDelay: ShortTime(fields.0),
                rootDispersion: ShortTime(fields.1),
                referenceId: fields.2,
                referenceTimestamp: Timestamp64(fields.3),
                originTimestamp: Timestamp64(fields.4)
            )
        )
    }

    private static func parseV5Fields(_ buffer: inout ByteBuffer, mode: UInt8) throws -> NTPPacket.NTPVersion {
        guard
            let fields = buffer.readMultipleIntegers(
                endianness: .big,
                as: (
                    UInt32,  // 0: Root Delay
                    UInt32,  // 1: Root Dispersion
                    UInt8,  // 2: Timescale
                    UInt8,  // 3: NTP Era
                    UInt16,  // 4: Flags
                    UInt64,  // 5: Server Cookie
                    UInt64  // 6: Client Cookie
                ).self
            )
        else {
            throw NTPParseErrors.V5ParseFailure()
        }
        guard let mode = NTPv5Mode(rawValue: mode) else {
            throw NTPParseErrors.V5ParseFailure()
        }
        return .v5(
            NTPPacket.NTPv5Fields(
                mode: mode,
                rootDelay: Time32(fields.0),
                rootDispersion: Time32(fields.1),
                timescale: NTPv5Timescale(rawValue: fields.2),
                era: fields.3,
                flags: NTPv5Flags(rawValue: fields.4),
                serverCookie: fields.5,
                clientCookie: fields.6
            )
        )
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

    /// Version is not one we support
    public struct UnsupportedVersion: NTPParseError { public let version: UInt8 }

    /// Parsing version 4 packets fail
    public struct V4ParseFailure: NTPParseError {}

    /// Parsing version 5 packets fail
    public struct V5ParseFailure: NTPParseError {}

    /// The extension field length is set to a value too low
    public struct ExtensionInvalidLength: NTPParseError {}

    /// An extension field's padding runs past the end of buffer
    public struct ExtensionTruncated: NTPParseError {}
}
