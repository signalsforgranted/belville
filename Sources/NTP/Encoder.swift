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

    /// Encode and write an NTPv5 packet to the given buffer
    ///
    /// - Parameters:
    ///   - packet: NTP packet to encode
    ///   - buffer: Destination buffer to write data into
    /// - Throws: When an extension has no wire encoding
    public static func writePacket(
        _ packet: NTPv5Packet,
        to buffer: inout ByteBuffer
    ) throws {
        buffer.writeMultipleIntegers(
            encodeLeapVersionMode(packet.leapIndicator, packet.version, packet.mode),
            packet.stratum,
            packet.poll,
            packet.precision,
            packet.rootDelay.toUInt32(),
            packet.rootDispersion.toUInt32(),
            packet.timescale.rawValue,
            packet.era,
            packet.flags.rawValue,
            packet.serverCookie,
            packet.clientCookie,
            packet.receiveTimestamp.rawValue,
            packet.transmitTimestamp.rawValue,
            endianness: .big,
            as: (
                UInt8,  //  leapIndicator, version, mode
                UInt8,  //  stratum
                Int8,  //   poll
                Int8,  //   precision
                UInt32,  // rootDelay
                UInt32,  // rootDispersion
                UInt8,  //  timescale
                UInt8,  //  era
                UInt16,  // flags
                UInt64, UInt64, UInt64, UInt64  // cookies and timestamps
            ).self
        )
        if packet.extensions != nil {
            for ext in packet.extensions! {
                try NTPExtension.to(ext, version: 5, to: &buffer)
            }
        }
    }

    /// Encode and write an NTPv4 packet to the given buffer
    ///
    /// - Parameters:
    ///   - packet: NTP packet to encode
    ///   - buffer: Destination buffer to write data into
    /// - Throws: When an extension has no wire encoding
    public static func writePacket(
        _ packet: NTPv4Packet,
        to buffer: inout ByteBuffer
    ) throws {
        buffer.writeMultipleIntegers(
            encodeLeapVersionMode(packet.leapIndicator, packet.version, packet.mode),
            packet.stratum,
            packet.poll,
            packet.precision,
            packet.rootDelay.toUInt32(),
            packet.rootDispersion.toUInt32(),
            packet.referenceId,
            packet.referenceTimestamp.rawValue,
            packet.originTimestamp.rawValue,
            packet.receiveTimestamp.rawValue,
            packet.transmitTimestamp.rawValue,
            endianness: .big,
            as: (
                UInt8,  //  leapIndicator, version, mode
                UInt8,  //  stratum
                Int8,  //   poll
                Int8,  //   precision
                UInt32,  // rootDelay
                UInt32,  // rootDispersion
                UInt32,  //  referenceId
                UInt64, UInt64, UInt64, UInt64  // timestamps
            ).self
        )

        if packet.extensions != nil {
            for ext in packet.extensions! {
                try NTPExtension.to(ext, version: 4, to: &buffer)
            }
        }
    }

    // This code was taken from https://github.com/apple/swift-ntp, Copyright Apple Inc. and
    // swift-ntp contributors.
    /// Convert the leap second indicator, version, and mode into an integer
    private static func encodeLeapVersionMode(
        _ leapIndicator: LeapIndicator,
        _ version: UInt8,
        _ mode: any NTPMode
    ) -> UInt8 {
        var mutableLIVM: UInt8 = 0
        mutableLIVM = (mutableLIVM & 0xc7) | UInt8(version) << 3
        mutableLIVM = (mutableLIVM & 0xf8) | UInt8(mode.rawValue as! UInt8)
        mutableLIVM = (mutableLIVM & 0x3f) | UInt8(leapIndicator.rawValue) << 6
        return mutableLIVM
    }
}
