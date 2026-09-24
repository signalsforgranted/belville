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

struct NTPParserFixtureTests {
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
        let packet = try NTPParser.parse(buffer).packet
        #expect(packet.version.wireValue == 4)
        #expect(packet.isRequest)
        #expect(
            packet.version
                == .v4(
                    NTPPacket.NTPv4Fields(
                        mode: .request,
                        rootDelay: ShortTime(0),
                        rootDispersion: ShortTime(0),
                        referenceId: 0,
                        referenceTimestamp: Timestamp64(0),
                        originTimestamp: Timestamp64(0)
                    )
                )
        )
        #expect(packet.transmitTimestamp == Timestamp64(0xed04_dcd9_46d6_d000))
    }

    @Test("NTPv5 -07 request packet parses from fixture")
    func testRequestV5Packet() throws {
        let buffer = try loadFixture(fileName: "ntp5-exp-v5-07-req.bin")
        #expect(buffer.readableBytes == 244)
        let packet = try NTPParser.parse(buffer).packet
        #expect(packet.version.wireValue == 5)
        #expect(packet.isRequest)
        #expect(packet.receiveTimestamp == .zero)
        #expect(packet.extensions![0] == .serverInformation(NTPv5ServerInformation(rawValue: 0)))
        #expect(packet.extensions![4] == .draftIdentification("draft-ietf-ntp-ntpv5-07"))
    }

    @Test("Fixture ntp5-exp-v5-09 request parses correctly")
    func ntpExp09() throws {
        let buffer = try loadFixture(fileName: "ntp5-exp-v5-09-req.bin")
        let packet = try NTPParser.parse(buffer).packet
        #expect(packet.version.wireValue == 5)
        #expect(packet.isRequest)
        #expect(
            packet.version
                == .v5(
                    NTPPacket.NTPv5Fields(
                        mode: .request,
                        rootDelay: Time32(0),
                        rootDispersion: Time32(0),
                        timescale: .UTC,
                        era: 0,
                        flags: NTPv5Flags([]),
                        serverCookie: 0,
                        clientCookie: 0x5671_6bf1_cef5_0e88
                    )
                )
        )
    }

    @Test("Fixture ntp5-exp-v5-09 response parses correctly")
    func ntp5Expv5Res09() throws {
        let buffer = try loadFixture(fileName: "ntp5-exp-v5-09-res.bin")
        let packet = try NTPParser.parse(buffer).packet
        #expect(
            packet.version
                == .v5(
                    NTPPacket.NTPv5Fields(
                        mode: .response,
                        rootDelay: Time32(0),
                        rootDispersion: Time32(0),
                        timescale: .UTC,
                        era: 0,
                        flags: [.synchronized],
                        serverCookie: 0,
                        clientCookie: 0x5671_6bf1_cef5_0e88
                    )
                )
        )
        #expect(packet.leapIndicator == .normal)
        #expect(packet.stratum == 1)
        #expect(packet.poll == -10)
        #expect(packet.precision == -20)
        #expect(packet.receiveTimestamp == Timestamp64(0xee07_57f9_9d43_bb84))
        #expect(packet.transmitTimestamp == Timestamp64(0xee07_57f9_9d9e_9ddb))
    }

    @Test("Fixture ntpdrs-v5-09 request parses correctly")
    func ntpdrs09() throws {
        let buffer = try loadFixture(fileName: "ntpdrs-v5-09-req.bin")
        let packet = try NTPParser.parse(buffer).packet
        #expect(packet.version.wireValue == 5)
        #expect(packet.isRequest)
        #expect(packet.extensions![1] == .referenceIdRequest(0, length: 16))
    }
}

struct NTPParserTests {

    /// A zeroed client-mode header of the given version, followed by raw extension field bytes
    func packet(version: UInt8, _ extensions: [UInt8]) -> ByteBuffer {
        var header = [UInt8](repeating: 0, count: 48)
        header[0] = version << 3 | 3  // Leap indicator 0, version, mode 3 (client)
        return ByteBuffer(bytes: header + extensions)
    }

    @Test("Zero-length extension fields parse", arguments: [UInt8(4), 5])
    func zeroLengthExtension(version: UInt8) throws {
        let packet = try NTPParser.parse(packet(version: version, [0x12, 0x34, 0x00, 0x04])).packet
        #expect(packet.extensions == [.unknownExtension(0x1234, [])])
    }

    @Test("Malformed extension fields are rejected")
    func malformedExtensions() {
        // NTPv4 lengths include padding, so must be a multiple of 4.
        #expect(throws: NTPParseErrors.ExtensionInvalidLength.self) {
            try NTPParser.parse(packet(version: 4, [0x01, 0x04, 0x00, 0x07, 0xaa, 0xbb, 0xcc]))
        }
        // Declared length runs past the end of the packet.
        #expect(throws: NTPErrors.ExtensionFieldTruncated.self) {
            try NTPParser.parse(packet(version: 5, [0xf5, 0x05, 0x39, 0x00]))
        }
        // Declared length too short for the type's fixed fields (Secondary Timestamp needs 12).
        #expect(throws: NTPErrors.ExtensionFieldTooShort.self) {
            try NTPParser.parse(packet(version: 5, [0xf5, 0x09, 0x00, 0x08, 0x00, 0x00, 0x00, 0x00]))
        }
        // NTS Authenticator whose 2-byte ciphertext is missing its 2 bytes of padding.
        #expect(throws: NTPErrors.ExtensionFieldTruncated.self) {
            try NTPParser.parse(
                packet(version: 5, [0x04, 0x04, 0x00, 0x0e, 0x00, 0x04, 0x00, 0x02, 1, 2, 3, 4, 5, 6, 0, 0])
            )
        }
    }

}
