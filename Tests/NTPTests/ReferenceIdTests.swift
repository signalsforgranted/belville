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
import Testing

@testable import NTP

struct ReferenceIdTests {

    @Test("IP addresses convert correctly")
    func referenceIdIPAddresses() throws {
        let v4 = try SocketAddress(ipAddress: "192.0.2.1", port: 123)
        #expect(ReferenceId.from(v4) == 0xc000_0201, "IPv4 address")

        let v6 = try SocketAddress(ipAddress: "2001:db8::1", port: 123)
        #expect(ReferenceId.from(v6) == 0x39ab_9b37, "IPv6 address")

        let collision = try SocketAddress(ipAddress: "2001:db8::1:825b:311b", port: 123)
        #expect(ReferenceId.from(collision) == 0xc000_0201, "IPv6 address that looks just like 192.0.2.1")
    }

    @Test("Encoding string-based reference ID")
    func encodeReferenceId() {
        #expect(ReferenceId.encode("GPS") == 0x4750_5300, "Valid GPS value")
        #expect(ReferenceId.encode("BELVILLE") == nil, "Value too long")
        #expect(ReferenceId.encode("G\0PS") == nil, "Null bytes are invalid")
        #expect(ReferenceId.encode("ベルヴィル") == nil, "Non-ASCII is invalid")
        #expect(ReferenceId.encode("") == nil, "Empty string is invalid")
    }

    @Test("Conversion to string behaves correctly")
    func describeReferenceId() {
        #expect(ReferenceId.describe(ReferenceId.encode("GPS")!, stratum: 1) == "GPS", "Padding trimmed")
        #expect(ReferenceId.describe(ReferenceId.encode("DENY")!, stratum: 0) == "DENY", "KoD")
        #expect(ReferenceId.describe(0xc000_0201, stratum: 2) == "192.0.2.1", "IPv4 address")
        #expect(ReferenceId.describe(0xc000_0201, stratum: 16) == "0xc0000201", "No meaning when unsynchronised")
        #expect(ReferenceId.describe(0, stratum: 0) == "0x00000000", "Empty value")
        #expect(ReferenceId.describe(0x0A41_4141, stratum: 1) == "0x0a414141", "No newlines")
    }
}
