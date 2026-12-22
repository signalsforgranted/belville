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
import NTS

/// NTS Server Handler
internal final class NTSServerHandler: ChannelDuplexHandler, Sendable {
    typealias InboundIn = ByteBuffer
    typealias InboundOut = [NTSRecord]
    typealias OutboundIn = [NTSRecord]
    typealias OutboundOut = ByteBuffer

    private let logger: Logger
    private let processor: NTSServerProcessor

    internal init(logger: Logger, processor: NTSServerProcessor) {
        self.logger = logger
        self.processor = processor
    }

    func channelActive(context: ChannelHandlerContext) {
        self.logger.info("NTS-KE connection from \(context.remoteAddress?.description ?? "unknown")")
        context.fireChannelActive()
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let buffer = unwrapInboundIn(data)
        let records: [NTSRecord]
        do {
            records = try NTSParser.parse(buffer)
        } catch {
            self.logger.warning("Unable to parse incoming NTS-KE request - \(error)")
            self.respond(self.processor.badRequest, context: context)
            return
        }
        let outcome = self.processor.handleRequest(records)
        var cookies: [[UInt8]] = []

        if case .success(let selectedProtocol?, let algorithm?) = outcome {
            do {
                let s2cKey = try NTSNIOSSLKeyExporter(
                    ntpVersion: selectedProtocol,
                    aeadAlgorithm: algorithm,
                    keyType: .serverToClient
                ).exportKey(context: context)
                let c2sKey = try NTSNIOSSLKeyExporter(
                    ntpVersion: selectedProtocol,
                    aeadAlgorithm: algorithm,
                    keyType: .clientToServer
                ).exportKey(context: context)
                let plaintext = NTSCookiePlaintext(
                    npn: selectedProtocol,
                    algorithm: algorithm,
                    serverToClientKey: s2cKey,
                    clientToServerKey: c2sKey
                )
                cookies = try (0..<8).map { _ in
                    try NTSCookie.seal(key: self.processor.config.cookieKey, plaintext: plaintext)
                }
            } catch {
                self.logger.warning("Unable to derive session keys or seal cookies - \(error)")
                self.respond(self.processor.internalServerErrorResponse, context: context, promise: nil)
                return
            }
        }
        self.respond(self.processor.buildResponse(outcome, cookies: cookies), context: context)
    }

    private func respond(_ records: [NTSRecord], context: ChannelHandlerContext, promise: EventLoopPromise<Void>? = nil)
    {
        var buffer = context.channel.allocator.buffer(capacity: 1024)
        do {
            try NTSEncoder.writePacket(records, to: &buffer)
        } catch {
            self.logger.warning("Unable to encode NTS-KE response - \(error)")
            return
        }
        context.writeAndFlush(wrapOutboundOut(buffer), promise: promise)
    }

    func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        self.respond(unwrapOutboundIn(data), context: context, promise: promise)
    }

    public func errorCaught(context: ChannelHandlerContext, error: any Error) {
        self.logger.warning("Error caught in NTS-KE handling - \(error)")
        context.close(promise: nil)
    }
}
