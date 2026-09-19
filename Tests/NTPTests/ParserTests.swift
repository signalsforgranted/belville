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
import SystemPackage
import Testing

@testable import NTP

struct NTPParserTests {
    // Fixture files (packets either generated synthetically or captured from
    // packet captures from other implementations live in a "Fixtures" subdirectory,
    // which we then declare in Package.swift for inclusion, and then here can access
    // to perform various tests.
    func loadFixture(fileName: String) throws -> ByteBuffer {
        let path = FilePath(#filePath)
            .removingLastComponent()
            .appending("Fixtures/\(fileName)")

        let fd = try FileDescriptor.open(path, .readOnly)
        defer { try? fd.close() }

        var bytes: [UInt8] = []
        var chunk = [UInt8](repeating: 0, count: 2048)
        while true {
            let bytesRead = try chunk.withUnsafeMutableBytes { try unsafe fd.read(into: $0) }
            if bytesRead == 0 { break }
            bytes.append(contentsOf: chunk[0..<bytesRead])
        }
        return ByteBufferAllocator().buffer(bytes: bytes)
    }

    @Test("NTPv4 packet parses from fixture")
    func testRequestV4Packet() throws {
        let buffer = try loadFixture(fileName: "ntpv4_client.bin")
        #expect(buffer.readableBytes == 48)
        let packet = try NTPParser.parseV4(buffer).packet
        #expect(packet.version == 4)
        #expect(packet.mode == .request)
    }

    @Test("NTPv5 -07 request packet parses from fixture")
    func testRequestV5Packet() throws {
        let buffer = try loadFixture(fileName: "ntp5-exp-v5-07-req.bin")
        #expect(buffer.readableBytes == 244)
        let packet = try NTPParser.parseV5(buffer).packet
        #expect(packet.version == 5)
        #expect(packet.mode == .request)
        #expect(!packet.flags.contains(.synchronized))
        #expect(packet.receiveTimestamp == .zero)
        #expect(packet.extensions![0] == .serverInformation(NTPv5ServerInformation(rawValue: 0)))
        #expect(packet.extensions![4] == .draftIdentification("draft-ietf-ntp-ntpv5-07"))
    }

    @Test("Fixture ntp5-exp-v5-09 request parses correctly")
    func ntpExp09() throws {
        let buffer = try loadFixture(fileName: "ntp5-exp-v5-09-req.bin")
        let packet = try NTPParser.parseV5(buffer).packet
        #expect(packet.version == 5)
        #expect(packet.mode == .request)
    }

    @Test("Fixture ntp5-exp-v5-09 response parses correctly")
    func ntp5Expv5Res09() throws {
        let buffer = try loadFixture(fileName: "ntp5-exp-v5-09-res.bin")
        let packet = try NTPParser.parseV5(buffer).packet
        #expect(packet.version == 5)
        #expect(packet.mode == .response)
        #expect(
            packet.flags.contains(.synchronized)
                && !packet.flags.contains(.interleaved)
                && !packet.flags.contains(.authenticationNak)
        )
    }

    @Test("Fixture ntpdrs-v5-09 request parses correctly")
    func ntpdrs09() throws {
        let buffer = try loadFixture(fileName: "ntpdrs-v5-09-req.bin")
        let packet = try NTPParser.parseV5(buffer).packet
        #expect(packet.version == 5)
        #expect(packet.mode == .request)
        #expect(packet.extensions![1] == .referenceIdRequest(0, length: 16))
    }
}
