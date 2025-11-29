import NIOCore

/// NTP Extension Fields
///
/// NTP version 4 introduced the concept of extension fields, which allow for
/// additional data to be sent as part of NTP messages in either direction. For
/// clients wanting to implicitly say they support a given extension field, in
/// most circumstances values are set to zero.
///
/// > Note: that payload structure and legnth varies between extension, and
///         padding is added to round lengths up.
public enum NTPExtension: Sendable, Hashable {

    /// Padding - internally we do not preserve the value of the padding from the wire,
    /// however the length of the padding is used.
    case padding(Int)

    /// Message Authentication Code
    case mac(NTPMac)

    /// Information for clients about which NTP versions are supported by the server.
    case serverInformation(NTPv5ServerInformation)

    /// Draft NTPv5 identifier, which will be removed upon publish of the final RFC
    case draftIdentification(String)

    /// Placeholder case for those extensions we don't support
    case unknownExtension(UInt16, [UInt8])
}

extension NTPExtension {

    /// Parse a given payload into one of the supported extension types.
    ///
    /// We don't preserve the length field of extensions as it can always be
    /// calculated. If an extension cannot be matched because it's unsupported,
    /// the `.unknownExtension` is used and the data left untransformed.
    /// - Parameters:
    ///     - type: The 2 byte type value
    ///     - length: Length of payload, minus the header length (4 bytes)
    ///     - buffer: The `ByteBuffer` to read from
    /// - Returns: A match from NTPExtension
    public static func from(_ type: UInt16, _ length: Int, to buffer: inout ByteBuffer) throws -> NTPExtension {

        // Note when adding new types:
        // Extension payloads are padded to the nearest 4 octets, so if you don't read all
        // bytes in the length, please call `buffer.moveReaderIndex()` and move it along.

        switch type {

        case 0xf501:  // Padding
            buffer.moveReaderIndex(forwardBy: length)
            return .padding(length)

        case 0xf502:  // MAC
            if let keyId = buffer.readInteger(endianness: .big, as: UInt32.self) {
                guard let mac = buffer.readBytes(length: length - 4) else {
                    throw NTPErrors.MacReadFailure()
                }
                return .mac(NTPMac(keyId: keyId, mac: mac))
            }

        case 0xf505:  // Server Information
            if let serverInfo = buffer.readInteger(endianness: .big, as: UInt16.self) {
                buffer.moveReaderIndex(forwardBy: (length - 2))
                return .serverInformation(
                    NTPv5ServerInformation(rawValue: serverInfo)
                )
            }

        case 0xf5ff:  // Draft Identification
            if let version = buffer.readString(length: length) {
                return .draftIdentification(version)
            }

        default:
            // TODO: Maybe don't default to empty
            let payload = buffer.readBytes(length: length) ?? []
            return .unknownExtension(type, payload)

        }
        return .unknownExtension(0, [])  // FIXME: This doesn't look right?
    }

    /// Convert a field into its wire formar.
    /// - Parameters:
    ///     - ext: The NTP extension (shortened to avoid keyword collision)
    ///     - buffer: The `ByteBuffer` to write to
    /// - Throws: whenever the buffer cannot be written to
    public static func to(_ ext: NTPExtension, to buffer: inout ByteBuffer) throws {
        guard (buffer.writeInteger(try match(ext), endianness: .big)) != 0 else {
            return
        }
        switch ext {

        case .padding(let length):
            buffer.writeRepeatingByte(0, count: length)

        case .mac(let mac):
            buffer.writeInteger(mac.keyId, endianness: .big)
        // TODO: handle logic to stop, calculate MAC, insert into buffer

        case .draftIdentification(let draft):
            buffer.writeInteger(draft.count, endianness: .big)
            buffer.writeString(draft)

        case .serverInformation(let serverinfo):
            // 2 bytes for value, 2 bytes "reserved"
            buffer.writeMultipleIntegers(4, serverinfo.rawValue, endianness: .big)

        default:
            break
        }

        // TODO: handle padding of each type as they should be rounded to nearest 4 octets

    }

    // Swift for reasons limits case enum types to either have the `rawValue`
    // accessible, or you can have attribute values - you can't have both. One
    // way around it is this - create a mapping of types to a value, in this
    // case, the extension ID. It's not good code because if one of the three
    // separate `switch()` blocks is incomplete/inconsistent, things can break.

    private static func match(_ ext: NTPExtension) throws -> UInt16 {
        switch ext {
        case .padding: return 0xf501
        case .mac: return 0xf502
        case .draftIdentification: return 0xf5ff
        case .serverInformation: return 0x505
        default: throw NTPErrors.UnsupportedExtension()
        }
    }
}

/// Server Information
///
/// This extension sets flags as to which versions of the NTP protocol are
/// supported by the server. Clients do not set any values, but its presence
/// tells the server implicitly that it supports this extension.
public struct NTPv5ServerInformation: OptionSet, Sendable, Hashable {
    public var rawValue: UInt16
    public init(rawValue: UInt16) {
        self.rawValue = rawValue
    }
    // Version 4
    static let ntpV4 = NTPv5ServerInformation(rawValue: 1 >> 4)

    // Version 5
    static let ntpV5 = NTPv5ServerInformation(rawValue: 1 >> 5)
}

/// Message Authentication Code
///
/// This comprises of a key identifier and a message authentication code,
/// using AES-CMAC and is calculated over the rest of the packet from header
/// until the extension. The length of the mac is determined by the key length.
public struct NTPMac: Sendable, Hashable {
    public var keyId: UInt32
    public var mac: [UInt8]
    public init(keyId: UInt32, mac: [UInt8]) {
        self.keyId = keyId
        self.mac = mac
    }
}

public protocol NTPError: Error, Equatable {}

// All errors in parsing or encoding of data
public enum NTPErrors: Sendable {

    // Reading the MAC extension field failed
    public struct MacReadFailure: NTPError {}

    // When encoding a packet and stumble upon an Extension that is unsupported
    public struct UnsupportedExtension: NTPError {}
}
