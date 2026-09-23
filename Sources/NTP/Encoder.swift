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

/// Encode a ``NTPPacket`` to the wire.
public struct NTPEncoder {

    /// Encode and write an NTP message to the given buffer
    ///
    /// - Parameters:
    ///   - packet: NTP message to encode
    ///   - buffer: Destination buffer to write data into
    /// - Throws: When an extension has no wire encoding
    public static func writePacket(
        _ packet: NTPPacket,
        to buffer: inout ByteBuffer
    ) throws {
        buffer.writeMultipleIntegers(
            encodeLeapVersionMode(packet.leapIndicator, packet.version),
            packet.stratum,
            packet.poll,
            packet.precision,
            endianness: .big,
            as: (UInt8, UInt8, Int8, Int8).self
        )

        switch packet.version {
        case .v4(let fields):
            buffer.writeMultipleIntegers(
                fields.rootDelay.toUInt32(),
                fields.rootDispersion.toUInt32(),
                fields.referenceId,
                fields.referenceTimestamp.rawValue,
                fields.originTimestamp.rawValue,
                endianness: .big,
                as: (UInt32, UInt32, UInt32, UInt64, UInt64).self
            )
        case .v5(let fields):
            buffer.writeMultipleIntegers(
                fields.rootDelay.toUInt32(),
                fields.rootDispersion.toUInt32(),
                fields.timescale.rawValue,
                fields.era,
                fields.flags.rawValue,
                fields.serverCookie,
                fields.clientCookie,
                endianness: .big,
                as: (UInt32, UInt32, UInt8, UInt8, UInt16, UInt64, UInt64).self
            )
        }

        buffer.writeMultipleIntegers(
            packet.receiveTimestamp.rawValue,
            packet.transmitTimestamp.rawValue,
            endianness: .big,
            as: (UInt64, UInt64).self
        )

        for ext in packet.extensions ?? [] {
            try NTPExtension.to(ext, version: packet.version.wireValue, to: &buffer)
        }
    }

    /// Convert the leap second indicator, version, and mode into an integer
    private static func encodeLeapVersionMode(
        _ leapIndicator: LeapIndicator,
        _ version: NTPPacket.NTPVersion
    ) -> UInt8 {
        let mode: UInt8 =
            switch version {
            case .v4(let fields): fields.mode.rawValue
            case .v5(let fields): fields.mode.rawValue
            }
        return (leapIndicator.rawValue << 6) | (version.wireValue << 3) | mode
    }
}
