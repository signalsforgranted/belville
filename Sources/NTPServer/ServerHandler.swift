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
import NIOPosix
import NTP

/// Channel Handler
///
/// Handle packets and convert them to/from NTPPacket types.
internal final class NTPServerHandler: ChannelDuplexHandler, Sendable {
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
        self.logger.trace("Received request from \(request.remoteAddress)")
        let parsedRequest: NTPResultPacket<NTPv5Packet>
        do {
            var peek = request.data
            let header = try NTPParser.parseHead(&peek)
            // TODO: Support v4
            guard header.version == 5 else {
                self.logger.debug("Dropping packet with version \(header.version) from \(request.remoteAddress)")
                return
            }
            parsedRequest = try NTPParser.parseV5(request.data)
            context.fireChannelRead(
                wrapInboundOut(AddressedEnvelope(remoteAddress: request.remoteAddress, data: parsedRequest))
            )
        } catch let error {
            // TODO: Metrics when packets fail to parse
            self.logger.error("Parsing of packet failed from \(request.remoteAddress) - \(error)")
        }
    }

    func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        let response = unwrapOutboundIn(data)
        var responseBuffer = context.channel.allocator.buffer(capacity: 1024)
        do {
            try NTPEncoder.writePacket(response.data.packet, to: &responseBuffer)
        } catch let error {
            self.logger.error("Unable to encode packet for response - \(error)")
            return
        }
        context.writeAndFlush(
            wrapOutboundOut(AddressedEnvelope(remoteAddress: response.remoteAddress, data: responseBuffer)),
            promise: promise
        )
    }

    public func errorCaught(context: ChannelHandlerContext, error: any Error) {
        self.logger.warning("Error caught in request handling: \(error)")
        context.close(promise: nil)
    }
}
