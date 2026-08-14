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
import Testing

@testable import NTP

struct NTPEncoderTests {
    @Test("can produce an NTPv5 packet")
    func testV5Encoding() throws {
        let packet = NTPv5Packet.default
        var buffer = ByteBufferAllocator().buffer(capacity: 1024)
        try NTPEncoder.writePacket(packet, to: &buffer)
        #expect(buffer.readableBytes == 48)

        let parsed = try NTPParser.parseV5(buffer).packet
        #expect(parsed == packet)
    }

    @Test("can encode an NTPv4 packet")
    func testV4Encoding() throws {
        let packet = NTPv4Packet.default
        var buffer = ByteBufferAllocator().buffer(capacity: 1024)
        try NTPEncoder.writePacket(packet, to: &buffer)

        let parsed = try NTPParser.parseV4(buffer).packet
        #expect(parsed == packet)
    }
}
