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

import Configuration
import Logging
import NIOCore
import NIOEmbedded
import NTS
import Testing

@testable import NTSServer

struct NTSServerHandlerTests {
    let channel: EmbeddedChannel
    let logger: Logger

    init() throws {
        self.channel = EmbeddedChannel()
        var logger = Logger(label: "NTSServerHandlerTests")
        logger.logLevel = .critical
        self.logger = logger

        let provider = MutableInMemoryProvider(initialValues: [
            "ntske.host": "loaclhost",
            "ntske.port": 4460,
        ])
        let config = NTSServerConfiguration(
            config: ConfigReader(provider: provider),
            cookieKey: .generate(),
            tlsConfig: .makeClientConfiguration()
        )
        let processor = NTSServerProcessor(config: config)
        try channel.pipeline.addHandler(NTSServerHandler(logger: logger, processor: processor)).wait()
    }

    @Test("Decodes a valid NTS-KE request")
    func decodesValidRequest() throws {
        var buffer = channel.allocator.buffer(capacity: 1024)
        try NTSEncoder.writePacket(.defaultRequest, to: &buffer)

        try channel.writeInbound(buffer)
        let response = try channel.readOutbound(as: ByteBuffer.self).map { try NTSParser.parse($0) }
        // defaultRequest offers NTPv4 however the server currently offers a hardcoded NTPv5,
        // For now we just kind of ignore the protocol.
        // TODO: Fix this when NTPv4 support comes around
        #expect(
            response == [
                .ntsNPN(true, []),
                .aeadAlgorithmNegotiation(true, [.AEAD_AES_SIV_CMAC_256]),
            ]
        )
    }

    @Test("Invalid requests are dropped")
    func invalidRequest() throws {
        var buffer = channel.allocator.buffer(capacity: 1024)
        buffer.writeBytes([0xff, 0xff, 0xff, 0xff])
        try channel.writeInbound(buffer)
        let response = try channel.readOutbound(as: ByteBuffer.self).map { try NTSParser.parse($0) }
        #expect(response == [.ntsError(true, .badRequest)])
    }
}
