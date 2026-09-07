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

import Clock
import Logging
import NIOCore
import NIOPosix
import NTP

/// Process inbound (and outbound) NTP messages from a client perspective.
internal final class NTPClientHandler: ChannelDuplexHandler, Sendable {
    typealias InboundIn = AddressedEnvelope<ByteBuffer>
    typealias InboundOut = AddressedEnvelope<NTPResultPacket<NTPv5Packet>>
    typealias OutboundIn = AddressedEnvelope<NTPResultPacket<NTPv5Packet>>
    typealias OutboundOut = AddressedEnvelope<ByteBuffer>

    private let logger: Logger

    internal init(logger: Logger) {
        self.logger = logger
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let request = unwrapInboundIn(data)
        self.logger.trace("Received response from \(request.remoteAddress)")
        var parsedRequest: NTPResultPacket<NTPv5Packet>
        do {
            parsedRequest = try NTPParser.parseV5(request.data)
        } catch {
            // TODO: Metrics when packets fail to parse
            self.logger.warning("Parsing of incoming packet failed from \(request.remoteAddress) - \(error)")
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
            try NTPEncoder.writePacket(request.data.packet, to: &requestBuffer)
        } catch {
            self.logger.warning("Unable to encode packet for request from \(request.remoteAddress) - \(error)")
            return
        }
        self.logger.trace("Sending request to \(context.remoteAddress!)")
        context.writeAndFlush(
            wrapOutboundOut(AddressedEnvelope(remoteAddress: request.remoteAddress, data: requestBuffer)),
            promise: promise
        )
    }

}
