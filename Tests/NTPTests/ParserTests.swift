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

import Foundation
import NIOCore
import Testing

@testable import NTP

// Fixture files (packets either generated synthetically or captured from
// packet captures from other implementations live in a "Fixtures" subdirectory,
// which we then declare in Package.swift for inclusion, and then here can access
// to perform various tests.
func loadFixture(fileName: String, type: String = "bin") throws -> Data {
    let url = URL(
        fileURLWithPath: Bundle.module.path(
            forResource: fileName,
            ofType: type,
            inDirectory: "Fixtures"
        )!
    )
    let data = try Data(contentsOf: url)
    return data
}

@Test func testRequestV5Packet() throws {
    let req = try loadFixture(fileName: "ntp5-exp_req")
    #expect(req.count == 244)
    var buffer = ByteBufferAllocator().buffer(capacity: req.count)
    buffer.writeBytes(req)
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

@Test func testRequestV4Packet() throws {
    let req = try loadFixture(fileName: "ntpv4_client")
    #expect(req.count == 48)
    var buffer = ByteBufferAllocator().buffer(capacity: req.count)
    buffer.writeBytes(req)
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
