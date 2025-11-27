import NIOCore

/// NTP packet parser
public struct NTPv5Parser {

    /// Attempt to parse an NTPv5 packet
    ///
    /// We aim to be in-line with the latest draft, however this might
    /// not always be the case. Fields that don't parse correctly may end up
    /// either being missing, or "truncated".
    ///
    /// - Parameters:
    ///     - buffer: A `ByteBuffer` with the packet(s)
    /// - Returns: A ``NTPv5Packet``, if parsing was successful
    public static func parsePacket(buffer: ByteBuffer) -> NTPv5Packet? {
        var buffer = buffer
        guard
            let bytesRead = buffer.readMultipleIntegers(
                endianness: .big,
                as: (
                    UInt8,  // 0: li, version, mode
                    UInt8,  // 1: stratum
                    Int8,  // 2: poll
                    Int8,  // 3: precision
                    UInt32,  // 4: rootDelay
                    UInt32,  // 5: rootDispersion
                    UInt8,  // 6: timescale
                    UInt8,  // 7: era
                    UInt16,  // 8: flags
                    UInt64, UInt64, UInt64, UInt64  // 9-12: cookies and timestamps
                ).self
            )
        else { return nil }
        return NTPv5Packet(
            li: LeapIndicator(rawValue: bytesRead.0 >> 6),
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
            receiveTimestamp: bytesRead.11,
            transmitTimestamp: bytesRead.12,
            extensions: parseExtensionFields(buffer: buffer)
        )
    }

    /// Parse out extensions which exist at the end of packet
    private static func parseExtensionFields(buffer: ByteBuffer) -> [NTPExtension] {
        var buffer = buffer
        var extensions: [NTPExtension] = []

        // FIXME: This should be done better than `guard let ... else { break }`
        while buffer.readableBytes >= 4 {
            guard let extType = buffer.readInteger(as: UInt16.self) else {
                break
            }

            guard let extLen = buffer.readInteger(as: UInt16.self) else {
                break
            }
            guard buffer.readableBytes >= extLen else {
                // Not enough bytes in the buffer, bail
                break
            }

            // Bail if length is zero
            if extLen == 0 {
                extensions.append(NTPExtension.from(extType, 0, to: &buffer))
                continue
            }

            guard let data = buffer.readBytes(length: Int(extLen - 4))
            else { break }
            let ext = NTPExtension.from(extType, Int(extLen), to: &buffer)
            extensions.append(ext)
        }
        return extensions
    }
}
