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
import NIOPosix
import NTS

/// NTS Server Handler
internal final class NTSServerHandler: ChannelInboundHandler, Sendable {
    typealias InboundIn = AddressedEnvelope<ByteBuffer>
    typealias InboundOut = AddressedEnvelope<[NTSRecord]>
    typealias OutboundIn = AddressedEnvelope<[NTSRecord]>
    typealias OutboundOut = AddressedEnvelope<ByteBuffer>

    private let config: NTSServerConfiguration
    private let processor: NTSServerProcessor
    private let logger: Logger

    internal init(config: NTSServerConfiguration, logger: Logger) {
        self.config = config
        self.processor = NTSServerProcessor(config: config)
        self.logger = logger
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let request = unwrapInboundIn(data)
        self.logger.trace("Received request from \(request.remoteAddress)")
        let parsedRequest: [NTSRecord]
        do {
            parsedRequest = try NTSParser.parse(request.data)
        } catch let error {
            // TODO: Add metrics when this happens
            self.logger.warning("Unable to parse incoming request! - \(error)")
            return
        }
        let response = self.processor.handleRequest(parsedRequest)

        var responseBuffer = context.channel.allocator.buffer(capacity: 1024)
        do {
            try NTSEncoder.writePacket(response, to: &responseBuffer)
        } catch {
            self.logger.warning("Unable to write NTS packet to buffer")
            return
        }

        self.logger.trace("Sending response to \(request.remoteAddress)")
        context.writeAndFlush(
            wrapOutboundOut(AddressedEnvelope(remoteAddress: request.remoteAddress, data: responseBuffer)),
            promise: nil
        )
    }

    public func errorCaught(context: ChannelHandlerContext, error: any Error) {
        // TODO: Log
        context.close(promise: nil)
    }
}
