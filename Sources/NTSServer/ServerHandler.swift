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
internal final class NTSServerHandler: ChannelDuplexHandler, Sendable {
    typealias InboundIn = ByteBuffer
    typealias InboundOut = [NTSRecord]
    typealias OutboundIn = [NTSRecord]
    typealias OutboundOut = ByteBuffer

    private let logger: Logger

    internal init(logger: Logger) {
        self.logger = logger
    }

    func channelActive(context: ChannelHandlerContext) {
        self.logger.info("NTS-KE connection from \(context.remoteAddress?.description ?? "unknown")")
        context.fireChannelActive()
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let buffer = unwrapInboundIn(data)
        do {
            let records = try NTSParser.parse(buffer)
            context.fireChannelRead(wrapInboundOut(records))
        } catch {
            self.logger.warning("Unable to parse incoming NTS-KE request - \(error)")
        }
    }

    func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        let records = unwrapOutboundIn(data)
        var buffer = context.channel.allocator.buffer(capacity: 1024)
        do {
            try NTSEncoder.writePacket(records, to: &buffer)
        } catch {
            self.logger.warning("Unable to encode NTS-KE response - \(error)")
            return
        }
        context.writeAndFlush(wrapOutboundOut(buffer), promise: promise)
    }

    public func errorCaught(context: ChannelHandlerContext, error: any Error) {
        self.logger.warning("Error caught in NTS-KE handling - \(error)")
        context.close(promise: nil)
    }
}
