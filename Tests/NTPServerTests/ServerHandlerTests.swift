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

import Configuration
import Logging
import NIOCore
import NIOEmbedded
import NTP
import Testing

@testable import NTPServer

struct NTPServerHandlerTests {

    @Test("NTP server handles a simple request")
    func handlerProcessesRequest() throws {
        let configProvider = MutableInMemoryProvider(initialValues: [
            "host": "[::]",
            "port": 123,
            "stratum": 1,
            "supported_version": 5,
            "supported_timescale": "UTC",
        ])
        let config = ConfigReader(provider: configProvider)
        let serverConfig = try NTPServerConfiguration(config: config)

        let channel = EmbeddedChannel()

        var logger = Logger(label: "NTPServerHandlerTests")
        logger.logLevel = .critical
        let handler = NTPServerHandler(config: serverConfig, logger: logger)

        try channel.pipeline.addHandler(handler).wait()
        var buffer = channel.allocator.buffer(capacity: 1024)

        try NTPEncoder.writePacket(NTPv5Packet.default, to: &buffer)
        let socket = try SocketAddress(unixDomainSocketPath: "/tmp/ignored")
        let envelope = AddressedEnvelope(remoteAddress: socket, data: buffer)
        try channel.writeInbound(envelope)

        let output = try channel.readOutbound(as: AddressedEnvelope<ByteBuffer>.self)
        let parsedOutput = try NTPParser.parseV5(output!.data)
        #expect(parsedOutput.receiveTimestamp != .zero)
        #expect(parsedOutput.transmitTimestamp != .zero)
        #expect(parsedOutput.mode == .response)

        _ = try? channel.finish()
    }

}
