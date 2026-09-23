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

struct NTPExtensionTests {

    @Test("NTP padding extension")
    func testPaddingExtension() async throws {
        var packet = NTPPacket.v5Request
        packet.extensions = [NTPExtension.padding(20)]
        var buffer = ByteBufferAllocator().buffer(capacity: 1024)
        try NTPEncoder.writePacket(packet, to: &buffer)
        #expect(buffer.readableBytes == 72)

        let parsed = try NTPParser.parse(buffer).packet
        #expect(parsed.extensions![0] == NTPExtension.padding(20))
    }

    @Test("Various NTP extensions")
    func testExtensions() async throws {

        let extensionTests: [NTPExtension] = [
            .padding(20),
            .referenceIdResponse([0, 1, 2, 3]),
            .serverInformation(NTPv5ServerInformation.ntpV4),
            .secondaryReceiveTimestamp(timescale: .TAI, era: 0, timestamp: 1234),
        ]

        for ext in extensionTests {
            var packet = NTPPacket.v5Request
            packet.extensions = [ext]
            var buffer = ByteBufferAllocator().buffer(capacity: 1024)
            try NTPEncoder.writePacket(packet, to: &buffer)
            #expect(buffer.readableBytes > 48)

            let parsed = try NTPParser.parse(buffer).packet
            #expect(parsed.extensions![0] == ext)
        }
    }

    @Test("Null termination removed from draft-identifier extension")
    func draftVersionRemovesNullTermination() throws {
        var packet = NTPPacket.v5Request
        packet.extensions = [
            .draftIdentification("draft-grant-ntp-not-real\0\0")
        ]
        var buffer = ByteBufferAllocator().buffer(capacity: 1024)
        try NTPEncoder.writePacket(packet, to: &buffer)
        let parsed = try NTPParser.parse(buffer).packet
        #expect(parsed.extensions![0] == .draftIdentification("draft-grant-ntp-not-real"))

    }

    @Test("Server identifier NTP extension")
    func serverIdentifier() throws {
        var packet = NTPPacket.v5Request
        packet.extensions = [
            .serverIdentifier("belville")
        ]
        var buffer = ByteBufferAllocator().buffer(capacity: 1024)
        try NTPEncoder.writePacket(packet, to: &buffer)
        let parsed = try NTPParser.parse(buffer).packet
        #expect(parsed.extensions![0] == .serverIdentifier("belville"))
    }

    @Test("NTS extensions")
    func ntsExtensions() throws {
        let ntsExtensions: [NTPExtension] = [
            .uniqueIdentifier([5, 6, 7, 8]),
            .ntsCookie([0, 1, 2, 3]),
            .ntsCookiePlaceholder(4),
            .ntsAuthenticator(nonce: [0x75, 0x74, 0x63], ciphertext: [0x74, 0x61, 0x69]),  // not-divisable by 4
            .ntsAuthenticator(nonce: [0x55, 0x54, 0x43, 0x30], ciphertext: [0x55, 0x54, 0x43, 0x5a]),
        ]
        for ext in ntsExtensions {
            var packet = NTPPacket.v5Request
            packet.extensions = [ext]
            var buffer = ByteBufferAllocator().buffer(capacity: 1024)
            try NTPEncoder.writePacket(packet, to: &buffer)
            #expect(buffer.readableBytes > 48)

            let parsed = try NTPParser.parse(buffer).packet
            #expect(parsed.extensions![0] == ext)
        }
    }

}
