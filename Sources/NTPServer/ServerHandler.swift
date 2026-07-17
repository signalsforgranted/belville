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
import NTP

/// Channel Handler
///
/// Handle packets and convert them to/from NTPPacket types.
internal final class NTPServerHandler: ChannelInboundHandler, Sendable {
    typealias InboundIn = AddressedEnvelope<ByteBuffer>
    typealias InboundOut = AddressedEnvelope<NTPv5Packet>
    typealias OutboundIn = AddressedEnvelope<NTPv5Packet>
    typealias OutboundOut = AddressedEnvelope<ByteBuffer>

    private let config: NTPServerConfiguration
    private let processor: NTPServerProcessor
    private let logger: Logger

    internal init(config: NTPServerConfiguration, logger: Logger) {
        self.config = config
        self.processor = NTPServerProcessor(config: config)
        self.logger = logger
    }

    // TODO: Refactor
    //       I'm unhappy with just shoving everything into channelRead(), which only
    //       thanks to some convenience works. But getting my head and code wrapped
    //       around ChannelHandler patterns has been difficult.
    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let request = unwrapInboundIn(data)
        self.logger.trace("Received request from \(request.remoteAddress)")
        let parsedRequest: NTPv5Packet
        do {
            // TODO: Support v4
            parsedRequest = try NTPParser.parseV5(request.data)
        } catch let error {
            // TODO: Log & Metrics when packets fail to parse
            self.logger.warning("Parsing of packet failed - \(error.localizedDescription)")
            return
        }
        guard let response = self.processor.handleRequest(parsedRequest) else {
            self.logger.warning("Invalid request, skipping...")
            return
        }

        var responseBuffer = context.channel.allocator.buffer(capacity: 1024)
        do {
            try NTPEncoder.writePacket(response, to: &responseBuffer)
        } catch {
            self.logger.warning("Unable to write packet to buffer")
            return
        }

        self.logger.trace("Sending response to \(request.remoteAddress)")
        context
            .writeAndFlush(
                wrapOutboundOut(AddressedEnvelope(remoteAddress: request.remoteAddress, data: responseBuffer)),
                promise: nil
            )
    }

    public func errorCaught(context: ChannelHandlerContext, error: any Error) {
        // TODO: Log
        context.close(promise: nil)
    }
}
