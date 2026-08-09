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
        try channel.pipeline.addHandler(NTSServerHandler(logger: logger)).wait()
    }

    @Test("Decodes a valid NTS-KE request")
    func decodesValidRequest() throws {
        var buffer = channel.allocator.buffer(capacity: 1024)
        try NTSEncoder.writePacket(.defaultRequest, to: &buffer)

        try channel.writeInbound(buffer)
        let decoded = try channel.readInbound(as: [NTSRecord].self)
        #expect(decoded == Array(NTSMessage.defaultRequest.dropLast()))
    }

    @Test("Invalid requests are dropped")
    func invalidRequest() throws {
        var buffer = channel.allocator.buffer(capacity: 1024)
        buffer.writeBytes([0xff, 0xff, 0xff, 0xff])
        try channel.writeInbound(buffer)
        let decoded = try channel.readInbound(as: [NTSRecord].self)
        #expect(decoded == nil)
    }
}
