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

/// Server Information
///
/// This extension sets flags as to which versions of the NTP protocol are
/// supported by the server. Clients do not set any values, but the presence
/// of this tells the server implicitly that it supports this extension.
public struct NTPv5ServerInformation: OptionSet, Sendable {
    public var rawValue: UInt16
    public init(rawValue: UInt16) {
        self.rawValue = rawValue
    }
    /// Version 4
    public static let ntpV4 = NTPv5ServerInformation(rawValue: 1 << (4 - 1))

    /// Version 5
    public static let ntpV5 = NTPv5ServerInformation(rawValue: 1 << (5 - 1))
}

/// NTP Extension Fields
///
/// NTP version 4 introduced the concept of extension fields, which allow for additional data to be
/// sent as part of NTP messages in either direction. For clients wanting to implicitly say they
/// support a given extension field, in most circumstances values are set to zero.
///
/// ## Unsupported Fields
/// Although we support many extensions, there's a few deliberately not supported, including:
///
/// * Correction Extension Field (`0xf506`): This is unsupported presently as it's used in managed
///     networks, not on public internet
///
/// * Reference Timestamp Extension Field (`0xf507`): As of NTPv5 draft -09 there is a comment
///     questioning if this field is needed
///
/// * Monotonic Receive Timestamp Extension Field (`0xf508`): Supporting this may be an improvement,
///     but likely not needed
///
public enum NTPExtension: Sendable, Equatable {

    /// Unique Identifier
    ///
    /// A random string of bytes used to detect replayed packets. Servers echo back exactly what the
    /// client sent.
    case uniqueIdentifier([UInt8])

    /// NTS Cookie
    ///
    /// Opaque to clients. Our version is defined in `NTSCookie` in the `NTS` target.
    case ntsCookie([UInt8])

    /// NTS Cookie Placeholder
    ///
    /// Signals the server should return additional cookies.
    case ntsCookiePlaceholder(Int)

    /// NTS Authenticator and Encrypted Extension Fields
    ///
    /// This carries the main cryptographic components for protecting NTP packets with NTS, but no
    /// AEAD key material or cryptographic computation happens here.
    case ntsAuthenticator(nonce: [UInt8], ciphertext: [UInt8])

    /// Padding
    ///
    /// We do not preserve the value of the padding from the wire, only the length of the padding.
    case padding(Int)

    /// Message Authentication Code
    ///
    /// This comprises of a key identifier and a message authentication code, using AES-CMAC and is
    /// calculated over the rest of the packet from header until the extension. The length of the
    /// mac is determined by the key length.
    case mac(keyId: UInt32, mac: [UInt8])

    /// Reference ID request
    ///
    /// Allows for clients to request part of the Bloom filter held by the server, to get an
    /// incremental update. We don't store the padding, it holds no explicit value and may be
    /// calculated when being encoded.
    case referenceIdRequest(UInt16, length: Int)

    /// Reference ID response
    ///
    /// This is a partial or full Bloom filters from a server's given state of observed upstream
    /// reference identifiers.
    case referenceIdResponse([UInt8])  // TODO: This should be its own type

    /// Information for clients about which NTP versions are supported by the server.
    case serverInformation(NTPv5ServerInformation)

    /// Secondary receive timestamp
    ///
    /// This allows for multiple timescales to be sent
    case secondaryReceiveTimestamp(timescale: NTPv5Timescale, era: UInt8, timestamp: UInt64)

    /// Draft NTPv5 identifier, which will be removed upon publish of the final RFC
    case draftIdentification(String)

    /// Server Identifier
    ///
    /// - SeeAlso:
    ///   - [draft-grant-ntp-server-identifier-extension-00](https://datatracker.ietf.org/doc/draft-grant-ntp-server-identifier-extension/)
    case serverIdentifier(String)

    /// Placeholder case for those extensions we don't support
    case unknownExtension(UInt16, [UInt8])
}

extension NTPExtension {

    /// Parse a given payload into one of the supported extension types.
    ///
    /// The length field of extensions is not preserved as it can always be calculated. If an
    /// extension cannot be matched because it's unsupported, the `.unknownExtension` is used and
    /// the data left untransformed.
    /// - Parameters:
    ///   - type: The 2 byte type value
    ///   - length: Declared field length, including the 4 byte header
    ///   - buffer: The `ByteBuffer` to read from
    /// - Returns: A match from ``NTPExtension``, or ``NTPExtension/unknownExtension(_:_:)`` when
    ///            the type is not recognised
    public static func from(_ type: UInt16, _ length: UInt16, to buffer: inout ByteBuffer) throws -> NTPExtension {

        if length > UInt16.max - 4 {
            throw NTPErrors.ExtensionFieldTooLong()
        } else if length < 4 {
            // A field cannot be shorter than its own header as the type and length is always 4
            // bytes, however zero-payload fields are permitted (at least in NTPv5)
            throw NTPErrors.ExtensionFieldTooShort()
        }
        let payloadLength: Int = Int(length - 4)

        // Note when adding new types: Extension payloads are padded to the nearest 4 octets for
        // NTPv4, so if you don't read all bytes in the length, please move the index along.
        switch type {

        case 0x0104:  // Unique Identifier (RFC 8915)
            if let identifier = buffer.readBytes(length: payloadLength) {
                return .uniqueIdentifier(identifier)
            }

        case 0x0204:  // NTS Cookie (RFC 8915)
            if let cookie = buffer.readBytes(length: payloadLength) {
                return .ntsCookie(cookie)
            }

        case 0x0304:  // NTS Cookie Placeholder (RFC 8915)
            // This value is not read, we just move on
            guard buffer.readSlice(length: payloadLength) != nil else {
                throw NTPErrors.ExtensionFieldTruncated()
            }
            return .ntsCookiePlaceholder(payloadLength)

        case 0x404:
            // NTS Authenticator and Encrypted Extension Fields
            guard
                let lengths = buffer.readMultipleIntegers(
                    endianness: .big,
                    as: (UInt16, UInt16).self  // 0: nonce length, 1: ciphertext length
                )
            else {
                throw NTPErrors.AuthenticatorReadFailure()
            }
            let (nonceLength, ciphertextLength) = (Int(lengths.0), Int(lengths.1))
            guard let nonce = buffer.readBytes(length: nonceLength) else { throw NTPErrors.AuthenticatorReadFailure() }
            let noncePadding = (4 - (nonceLength % 4)) % 4
            guard buffer.readSlice(length: noncePadding) != nil else {
                throw NTPErrors.ExtensionFieldTruncated()
            }

            guard let ciphertext = buffer.readBytes(length: ciphertextLength) else {
                throw NTPErrors.AuthenticatorReadFailure()
            }
            let ciphertextPadding = (4 - (ciphertextLength % 4)) % 4
            let totalRead = 4 + nonceLength + noncePadding + ciphertextLength + ciphertextPadding
            // The remainder is additional padding, whose minimum length we do not validate here.
            guard payloadLength >= totalRead else { throw NTPErrors.AuthenticatorReadFailure() }
            guard buffer.readSlice(length: payloadLength - totalRead) != nil else {
                throw NTPErrors.ExtensionFieldTruncated()
            }
            return .ntsAuthenticator(nonce: nonce, ciphertext: ciphertext)

        case 0xf101:  // draft-grant-ntp-server-identifier-extension-00
            if var serverIdentifier = buffer.readString(length: payloadLength) {
                serverIdentifier.removeAll(where: { $0 == "\0" })
                return .serverIdentifier(serverIdentifier)
            }

        case 0xf501:  // Padding
            guard buffer.readSlice(length: payloadLength) != nil else {
                throw NTPErrors.ExtensionFieldTruncated()
            }
            return .padding(payloadLength)

        case 0xf502:  // MAC
            if let keyId = buffer.readInteger(endianness: .big, as: UInt32.self) {
                guard let mac = buffer.readBytes(length: (payloadLength - 4)) else {
                    throw NTPErrors.MacReadFailure()
                }
                return .mac(keyId: keyId, mac: mac)
            }

        case 0xf503:  // Reference ID Request
            if let offset = buffer.readInteger(endianness: .big, as: UInt16.self) {
                guard buffer.readSlice(length: payloadLength - 2) != nil else {
                    throw NTPErrors.ExtensionFieldTruncated()
                }
                return .referenceIdRequest(offset, length: payloadLength)
            }

        case 0xf504:  // Reference ID Response
            if let bloomFilterChunk = buffer.readBytes(length: payloadLength) {
                return .referenceIdResponse(bloomFilterChunk)
            }

        case 0xf505:  // Server Information
            if let serverInfo = buffer.readInteger(endianness: .big, as: UInt16.self) {
                guard buffer.readSlice(length: payloadLength - 2) != nil else {
                    throw NTPErrors.ExtensionFieldTruncated()
                }
                return .serverInformation(
                    NTPv5ServerInformation(rawValue: serverInfo)
                )
            }

        case 0xf509:  // Secondary Timestamp
            if let timestamp = buffer.readMultipleIntegers(
                endianness: .big,
                as: (
                    UInt8,  //  0: Timescale
                    UInt8,  //  1: Era
                    UInt16,  // 2: Reserved (Unused)
                    UInt64  //  3: Timestamp
                ).self
            ) {
                return .secondaryReceiveTimestamp(
                    timescale: NTPv5Timescale(rawValue: timestamp.0),
                    era: timestamp.1,
                    timestamp: timestamp.3
                )
            }

        case 0xf5ff:  // Draft Identification
            if var version = buffer.readString(length: payloadLength) {
                version.removeAll(where: { $0 == "\0" })
                return .draftIdentification(version)
            }

        default:
            // TODO: Maybe don't default to empty
            let payload = buffer.readBytes(length: payloadLength) ?? []
            return .unknownExtension(type, payload)

        }
        return .unknownExtension(0, [])
    }

    /// Convert a field into its wire format
    ///
    /// - Parameters:
    ///   - ext: The NTP extension (shortened to avoid keyword collision)
    ///   - version: NTP version to encode under, as padding rules differ between versions 4 and 5
    ///   - buffer: The `ByteBuffer` to write to
    /// - Throws: When the extension has no wire encoding
    public static func to(_ ext: NTPExtension, version: UInt8, to buffer: inout ByteBuffer) throws {
        var payloadBuffer = ByteBufferAllocator().buffer(capacity: 1024)  // TODO: Too much?

        switch ext {

        case .uniqueIdentifier(let uniqueIdentifier):
            payloadBuffer.writeBytes(uniqueIdentifier)

        case .ntsCookie(let cookie):
            payloadBuffer.writeBytes(cookie)

        case .ntsCookiePlaceholder(let length):
            payloadBuffer.writeRepeatingByte(0, count: length)

        case .ntsAuthenticator(let nonce, let ciphertext):
            payloadBuffer.writeMultipleIntegers(
                UInt16(nonce.count),
                UInt16(ciphertext.count),
                endianness: .big
            )
            payloadBuffer.writeBytes(nonce)
            payloadBuffer.writeRepeatingByte(0, count: (4 - (nonce.count % 4)) % 4)
            payloadBuffer.writeBytes(ciphertext)
            payloadBuffer.writeRepeatingByte(0, count: (4 - (ciphertext.count % 4)) % 4)

        case .serverIdentifier(let serverIdentifier):
            payloadBuffer.writeString(serverIdentifier)

        case .padding(let length):
            payloadBuffer.writeRepeatingByte(0, count: length)

        case .mac(let keyId, _):
            payloadBuffer.writeInteger(keyId, endianness: .big)
        // TODO: handle logic to stop, calculate MAC, insert into buffer

        case .referenceIdRequest(let offset, let length):
            payloadBuffer.writeInteger(offset, endianness: .big)
            payloadBuffer.writeRepeatingByte(0, count: max(0, length - 2))

        case .referenceIdResponse(let bloomFilterSegment):
            payloadBuffer.writeBytes(bloomFilterSegment)

        case .serverInformation(let serverinfo):
            // 2 bytes for value, 2 bytes "reserved"
            payloadBuffer.writeMultipleIntegers(serverinfo.rawValue, UInt16(0), endianness: .big)

        case .secondaryReceiveTimestamp(let timescale, let era, let timestamp):
            payloadBuffer.writeMultipleIntegers(timescale.rawValue, era, UInt16(0), timestamp, endianness: .big)

        case .draftIdentification(let draft):
            payloadBuffer.writeString(draft)
f
        case .unknownExtension(let identifier, let payload):
            payloadBuffer.writeInteger(identifier)
            payloadBuffer.writeBytes(payload)
        }

        // Extension fields must be padded to the nearest 4 bytes.
        let unpaddedLength = payloadBuffer.readableBytes
        let padding = (4 - (unpaddedLength % 4)) % 4

        let declaredPayloadLength = version == 4 ? unpaddedLength + padding : unpaddedLength

        payloadBuffer.writeRepeatingByte(0, count: padding)

        let extType = try match(ext)
        let finalLength = UInt16((declaredPayloadLength + 4))
        buffer.writeMultipleIntegers(extType, finalLength, endianness: .big)
        buffer.writeBuffer(&payloadBuffer)
    }

    // Swift for reasons limits case enum types to either have the `rawValue` accessible, or you can
    // have attribute values - you can't have both. One way around it is this trick by create a
    // mapping of types to a value, in this case, the extension ID. It's not good code because if
    // one of the three separate `switch()` blocks is incomplete/inconsistent, things can break.

    private static func match(_ ext: NTPExtension) throws -> UInt16 {
        switch ext {

        case .uniqueIdentifier: return 0x104
        case .ntsCookie: return 0x204
        case .ntsCookiePlaceholder: return 0x304
        case .ntsAuthenticator: return 0x404
        case .serverIdentifier: return 0xf101
        case .padding: return 0xf501
        case .mac: return 0xf502
        case .referenceIdRequest: return 0xf503
        case .referenceIdResponse: return 0xf504
        case .serverInformation: return 0xf505
        case .secondaryReceiveTimestamp: return 0xf509

        case .draftIdentification: return 0xf5ff

        case .unknownExtension(let type, _): return type
        }
    }
}

public protocol NTPError: Error, Equatable {}

/// All errors in parsing or encoding of data
public enum NTPErrors: Sendable {

    /// Reading the MAC extension field failed
    public struct MacReadFailure: NTPError {}

    /// Encoding a packet encountered an unsupported extension
    public struct UnsupportedExtension: NTPError {}

    /// The reported length of an extension field is too long
    public struct ExtensionFieldTooLong: NTPError {}

    /// The length of an extension field is less than 4 bytes
    public struct ExtensionFieldTooShort: NTPError {}

    /// Length of the extension field does not match what's left to read
    public struct ExtensionFieldTruncated: NTPError {}

    /// An unknown version 5 timescale is set
    public struct UnknownTimescale: NTPError {}

    /// Reading the NTS authenticator field payload failed
    public struct AuthenticatorReadFailure: NTPError {}
}
