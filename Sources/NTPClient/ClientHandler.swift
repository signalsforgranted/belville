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

import Clock
import Logging
import NIOCore
import NIOPosix
import NTP

internal final class NTPClientHandler: ChannelDuplexHandler, Sendable {
    typealias InboundIn = AddressedEnvelope<ByteBuffer>
    typealias InboundOut = AddressedEnvelope<NTPv5Packet>
    typealias OutboundIn = AddressedEnvelope<NTPv5Packet>
    typealias OutboundOut = AddressedEnvelope<ByteBuffer>

    private let config: NTPClientConfiguration
    private let logger: Logger

    internal init(config: NTPClientConfiguration, logger: Logger) {
        self.config = config
        self.logger = logger
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let request = unwrapInboundIn(data)
        self.logger.trace("Received response from \(request.remoteAddress)")
        var parsedRequest: NTPv5Packet
        do {
            parsedRequest = try NTPParser.parseV5(request.data)
        } catch {
            // TODO: Log & Metrics when packets fail to parse
            self.logger.warning("Parsing of incoming packet failed")
            return
        }

        // TODO: Make timestamp for receiving, pass it on
        context.fireChannelRead(
            self.wrapInboundOut(
                AddressedEnvelope(
                    remoteAddress: request.remoteAddress,
                    data: parsedRequest
                )
            )
        )
    }

    func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        let request = unwrapOutboundIn(data)
        var requestBuffer = context.channel.allocator.buffer(capacity: 1024)
        do {
            try NTPEncoder.writePacket(request.data, to: &requestBuffer)
        } catch {
            self.logger.warning("Unable to encode packet for request!")
            return
        }
        self.logger.trace("Sending request to \(context.remoteAddress!)")
        context.writeAndFlush(
            wrapOutboundOut(AddressedEnvelope(remoteAddress: request.remoteAddress, data: requestBuffer)),
            promise: promise
        )
    }

}
