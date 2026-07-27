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
            let bytesRead = try chunk.withUnsafeMutableBytes { try fd.read(into: $0) }
            if bytesRead == 0 { break }
            bytes.append(contentsOf: chunk[0..<bytesRead])
        }
        return ByteBufferAllocator().buffer(bytes: bytes)
    }

    @Test("NTPv5 packet parses from fixture")
    func testRequestV5Packet() throws {
        let buffer = try loadFixture(fileName: "ntp5-exp_req.bin")
        #expect(buffer.readableBytes == 244)
        var packet: NTPv5Packet
        do {
            packet = try NTPParser.parseV5(buffer)
        } catch let error {
            Issue.record("Failed to parse packet - \(error.localizedDescription)")
            return
        }
        #expect(packet.version == 5)
        #expect(packet.mode == .request)
        #expect(!packet.flags.contains(.synchronized))
        #expect(packet.receiveTimestamp == Timestamp64(0))
        #expect(packet.extensions![0] == .serverInformation(NTPv5ServerInformation(rawValue: 0)))
        let draftVersion = "draft-ietf-ntp-ntpv5-07"
        #expect(packet.extensions![4] == .draftIdentification(draftVersion))
    }

    @Test("NTPv4 packet parses from fixture")
    func testRequestV4Packet() throws {
        let buffer = try loadFixture(fileName: "ntpv4_client.bin")
        #expect(buffer.readableBytes == 48)
        var packet: NTPv4Packet
        do {
            packet = try NTPParser.parseV4(buffer)
        } catch {
            Issue.record("Failed to parse packet")
            return
        }
        #expect(packet.version == 4)
        #expect(packet.mode == .request)
    }
}
