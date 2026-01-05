import NIOCore

/// NTP packet parser
public struct NTPv5Parser {

    /// Parse an NTPv5 packet
    ///
    /// We aim to be in-line with the latest draft, however this might
    /// not always be the case. Fields that don't parse correctly may end up
    /// either being missing, or "truncated".
    ///
    /// - Parameters:
    ///     - buffer: A `ByteBuffer` with the packet(s)
    /// - Returns: A ``NTPv5Packet`` if parsing was successful
    /// - Throws: When the buffer cannot be read, or parsing fails
    public static func parsePacket(buffer: ByteBuffer) throws -> NTPv5Packet {
        var buffer = buffer
        guard
            let bytesRead = buffer.readMultipleIntegers(
                endianness: .big,
                as: (
                    UInt8,  //  0: li, version, mode
                    UInt8,  //  1: stratum
                    Int8,  //   2: poll
                    Int8,  //   3: precision
                    UInt32,  // 4: rootDelay
                    UInt32,  // 5: rootDispersion
                    UInt8,  //  6: timescale
                    UInt8,  //  7: era
                    UInt16,  // 8: flags
                    UInt64, UInt64, UInt64, UInt64  // 9-12: cookies and timestamps
                ).self
            )
        else { throw NTPParseErrors.ParseFailure() }
        return NTPv5Packet(
            leapIndicator: LeapIndicator(rawValue: bytesRead.0 >> 6),
            version: ((bytesRead.0 >> 3) & 0b111),
            mode: NTPv5Mode(rawValue: (bytesRead.0 & 0b111)),
            stratum: bytesRead.1,
            poll: bytesRead.2,
            precision: bytesRead.3,
            rootDelay: bytesRead.4,
            rootDispersion: bytesRead.5,
            timescale: NTPv5Timescale(rawValue: bytesRead.6),
            era: bytesRead.7,
            flags: NTPv5Flags(rawValue: bytesRead.8),
            serverCookie: bytesRead.9,
            clientCookie: bytesRead.10,
            receiveTimestamp: Timestamp64(bytesRead.11),
            transmitTimestamp: Timestamp64(bytesRead.12),
            extensions: try parseExtensionFields(buffer: buffer)
        )
    }

    /// Parse out extensions which exist at the end of packet
    ///
    /// - Parameters:
    ///     - buffer: The given ByteBuffer to read from
    /// - Returns: An array containing ``NTPExtension``
    /// - Throws: Either when the buffer can't be read or parsing failed
    private static func parseExtensionFields(buffer: ByteBuffer) throws -> [NTPExtension] {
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
        }
        return extensions
    }
}

public protocol NTPParseError: Error, Equatable {}

public enum NTPParseErrors: Sendable {
    /// When reading the buffer string fails
    public struct ParseFailure: NTPParseError {}
}
