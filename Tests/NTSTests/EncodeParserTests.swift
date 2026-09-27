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

@testable import NTS

// Unlike NTP Parser/Encoder tests, real world fixture data is hard to come by,
// given it's always done under the cloak of TLS. So for now we will "dogfood" it
// (aka parser and encoder can just process things). This will assert they are
// either **both** correct or incorrect*, and later integration/interop testing
// can confirm any issues.
//
// * Sometimes this doesn't always happen in edge cases.
struct NTSEncoderTests {

    // Encoded end of message, useful for testing encoding of other records
    let rawEndOfMessage: [UInt8] = [0x80, 0x00, 0x00, 0x00]

    @Test("NTS payload parses successfully")
    func testNTSParse() throws {
        let request: [NTSRecord] = [
            .ntsNPN(true, [.NTPv4, .NTPv5Draft]),
            .aeadAlgorithmNegotiation(true, [.AEAD_AES_SIV_CMAC_256]),
            .cookie(false, [0, 1, 2, 3, 4]),
            .serverNegotiation(false, "test-server"),
            .portNegotiation(false, 4460),
            .ntpv5DraftVersion(false, "draft-belville-test"),
            .unknownRecordType(false, UInt16(0xf09), [1, 2, 3, 4]),
        ]
        var buffer = ByteBufferAllocator().buffer(capacity: 1024)
        try NTSEncoder.writePacket(request, to: &buffer)
        #expect(buffer.readableBytes > 31)
        let got: [NTSRecord] = try NTSParser.parse(buffer)
        #expect(got == request)
    }

    @Test("NTS end-of-message type premature stops all further parsing")
    func testEndOfMessage() throws {
        let request: [NTSRecord] = [
            .ntsNPN(true, [.NTPv4]),
            .serverNegotiation(false, "test-server"),
            .endOfMessage,
            .portNegotiation(false, 4460),
        ]
        let expected: [NTSRecord] = [
            .ntsNPN(true, [.NTPv4]),
            .serverNegotiation(false, "test-server"),
        ]
        var buffer = ByteBufferAllocator().buffer(capacity: 1024)
        try NTSEncoder.writePacket(request, to: &buffer)
        let got: [NTSRecord] = try NTSParser.parse(buffer)

        #expect(got == expected)
    }

    @Test("End of Message encodes correctly")
    func testEndOfMessageEncoding() throws {
        var buffer = ByteBufferAllocator().buffer(capacity: 1024)
        try NTSEncoder.writePacket([.endOfMessage], to: &buffer)
        #expect(buffer.readableBytes == 4)
        #expect(Array(buffer.readableBytesView) == [0x80, 0x00, 0x00, 0x00])
    }

    @Test("Error record encodes correctly")
    func testErrorRecordEncoding() throws {
        var buffer = ByteBufferAllocator().buffer(capacity: 1024)
        try NTSEncoder.writePacket([.ntsError(true, .badRequest), .endOfMessage], to: &buffer)
        #expect(buffer.readableBytes == 10)
        #expect(Array(buffer.readableBytesView) == [0x80, 0x02, 0x00, 0x02, 0x00, 0x01] + rawEndOfMessage)
    }

    @Test("Warning record encodes correctly")
    func testWarningRecordEncoding() throws {
        var buffer = ByteBufferAllocator().buffer(capacity: 1024)
        try NTSEncoder.writePacket([.ntsWarning(true, 42), .endOfMessage], to: &buffer)
        #expect(buffer.readableBytes == 10)
        #expect(Array(buffer.readableBytesView) == [0x80, 0x03, 0x00, 0x02, 0x00, 0x2A] + rawEndOfMessage)
    }

    @Test("No end of message throws an error when parsing")
    func testTruncatedMessage() throws {
        let request: [NTSRecord] = [
            .ntsNPN(true, [.NTPv4]), .serverNegotiation(false, "test-server"), .portNegotiation(false, 4460),
        ]
        var buffer = ByteBufferAllocator().buffer(capacity: 1024)
        try NTSEncoder.writePacket(request, to: &buffer)
        buffer.moveWriterIndex(to: buffer.writerIndex - 4)

        #expect(throws: NTSParseErrors.IncompleteMessage.self) {
            let _ = try NTSParser.parse(buffer)
        }
    }

    @Test("Non-ASCII characters are rejected from records carrying a string")
    func testNonASCIIisRejected() throws {
        var serverBuffer = ByteBufferAllocator().buffer(capacity: 1024)

        let serverNegotiation: [NTSRecord] = [.serverNegotiation(false, "🕰️")]
        try NTSEncoder.writePacket(serverNegotiation, to: &serverBuffer)
        #expect(throws: NTSParseErrors.ServerNegotiationParseFailure()) {
            let _ = try NTSParser.parse(serverBuffer)
        }

        var draftBuffer = ByteBufferAllocator().buffer(capacity: 1024)
        let draftVersion: [NTSRecord] = [.ntpv5DraftVersion(false, "draft-belville-⏱️")]
        try NTSEncoder.writePacket(draftVersion, to: &draftBuffer)
        #expect(throws: NTSParseErrors.DraftVersionParseFailure()) {
            let _ = try NTSParser.parse(draftBuffer)
        }
    }
}
