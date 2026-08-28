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

import Logging
import NIOCore
import NIOEmbedded
import NTP
import Testing

@testable import NTPServer

struct NTPServerHandlerTests {

    var logger = Logger(label: "NTPServerHandlerTests")
    let channel = EmbeddedChannel()
    let socket: SocketAddress

    init() throws {
        self.logger.logLevel = .critical
        try self.channel.pipeline.addHandler(NTPServerHandler(logger: self.logger)).wait()

        // I've been assured that under the hood this doesn't actully touch the filesystem,
        // and that it justs constructs an in-memory `sockaddr_un`.
        self.socket = try SocketAddress(unixDomainSocketPath: "/tmp/ignored")
    }

    @Test("Handler decodes valid request")
    func decodesValidRequest() throws {
        var buffer = channel.allocator.buffer(capacity: 1024)
        try NTPEncoder.writePacket(NTPv5Packet.default, to: &buffer)
        try channel.writeInbound(AddressedEnvelope(remoteAddress: self.socket, data: buffer))

        let decoded = try channel.readInbound(as: AddressedEnvelope<NTPResultPacket<NTPv5Packet>>.self)
        #expect(decoded?.data.packet.mode == .request)
        _ = try? channel.finish()
    }

    @Test("Malformed inbound data is dropped")
    func malformedRequest() throws {
        var buffer = channel.allocator.buffer(capacity: 4)
        buffer.writeBytes([0xff, 0xff, 0xff, 0xff])
        try channel.writeInbound(AddressedEnvelope(remoteAddress: self.socket, data: buffer))
        #expect(try channel.readInbound(as: AddressedEnvelope<NTPResultPacket<NTPv5Packet>>.self) == nil)
        _ = try? channel.finish()
    }

    @Test("Outbound packets are correctly encoded")
    func encodeResponse() throws {
        try channel.writeOutbound(
            AddressedEnvelope(
                remoteAddress: self.socket,
                data: NTPResultPacket(packet: NTPv5Packet.default, associatedData: nil)
            )
        )
        let output = try channel.readOutbound(as: AddressedEnvelope<ByteBuffer>.self)
        let parsed = try NTPParser.parseV5(output!.data).packet
        #expect(parsed.mode == .request)
    }

}
