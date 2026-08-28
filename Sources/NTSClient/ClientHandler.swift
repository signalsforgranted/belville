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
import NIOTLS
import NTS

internal final class NTSClientHandler: ChannelDuplexHandler, Sendable {
    typealias InboundIn = ByteBuffer
    typealias InboundOut = [NTSRecord]
    typealias OutboundIn = [NTSRecord]
    typealias OutboundOut = ByteBuffer

    private let logger: Logger
    private let alpns: [String]

    internal init(logger: Logger, alpns: [String]) {
        self.logger = logger
        self.alpns = alpns
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if case TLSUserEvent.handshakeCompleted(negotiatedProtocol: let negotiated) = event {
            guard let negotiated, self.alpns.contains(negotiated) else {
                self.logger.error("NTS-KE server negotiated \(negotiated ?? "no protocol")")
                context.fireErrorCaught(NTSClientHandlerErrors.ALPNFailedToNegotiate())
                context.close(promise: nil)
                return
            }
        }
        context.fireUserInboundEventTriggered(event)
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        do {
            context.fireChannelRead(self.wrapInboundOut(try NTSParser.parse(self.unwrapInboundIn(data))))
        } catch {
            self.logger.warning("Failed to parse incoming NTS-KE response from server - \(error)")
            context.fireErrorCaught(error)
        }
    }

    func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        var buffer = context.channel.allocator.buffer(capacity: 1024)
        do {
            try NTSEncoder.writePacket(self.unwrapOutboundIn(data), to: &buffer)
        } catch {
            self.logger.warning("Unable to encode NTS-KE request - \(error)")
            promise?.fail(error)
            return
        }
        context.writeAndFlush(self.wrapOutboundOut(buffer), promise: promise)
    }

    func errorCaught(context: ChannelHandlerContext, error: any Error) {
        self.logger.warning("Error caught during NTS-KE request handling - \(error)")
        context.fireErrorCaught(error)
    }
}

public protocol NTSClientHandlerError: Error, Equatable {}
public enum NTSClientHandlerErrors: Sendable {
    /// When request failed to negotiate an ALPN
    public struct ALPNFailedToNegotiate: NTSClientHandlerError {}
}
