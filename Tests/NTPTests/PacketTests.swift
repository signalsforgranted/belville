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

struct NTPPacketTests {

    @Test("NTPv5 Flags are correctly handled")
    func testV5Flags() {
        #expect(NTPv5Flags.synchronized.rawValue == 0x1)
        #expect(NTPv5Flags.interleaved.rawValue == 0x2)
        #expect(NTPv5Flags.authenticationNak.rawValue == 0x4)

        let emptyFlags = NTPv5Flags([])
        #expect(!emptyFlags.contains(.synchronized))
        #expect(!emptyFlags.contains(.interleaved))
        #expect(!emptyFlags.contains(.authenticationNak))
    }

    @Test("NTPv5 Flags remain distinct")
    func testFlagsRoundTrip() throws {
        var packet = NTPv5Packet.default
        packet.flags = [.synchronized, .interleaved]

        var buffer = ByteBufferAllocator().buffer(capacity: 1024)
        try NTPEncoder.writePacket(packet, to: &buffer)
        let parsed = try NTPParser.parseV5(buffer).packet

        #expect(parsed.flags.rawValue == 0x3)
        #expect(parsed.flags.contains(.synchronized))
        #expect(parsed.flags.contains(.interleaved))
        #expect(!parsed.flags.contains(.authenticationNak))
    }

}
