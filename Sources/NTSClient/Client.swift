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
import NIOSSL
import NTS

///
public struct NTSClient: Sendable {
    public let config: NTSClientConfiguration
    private let logger: Logger
    private let group: MultiThreadedEventLoopGroup
    private let sslContext: NIOSSLContext

    public init(config: NTSClientConfiguration, logger: Logger, group: MultiThreadedEventLoopGroup) throws {
        self.config = config
        self.logger = logger
        self.group = group
        self.sslContext = try NIOSSLContext(configuration: config.tlsConfig)
    }

}

extension NTSClient {

    public func handshake() async throws -> NTSSession {
        let config = self.config
        let logger = self.logger
        let processor = NTSClientProcessor(config: config)

        // SNI can't carry an IP address
        let hostname: String? =
            (try? SocketAddress(ipAddress: config.host, port: config.port)) == nil ? config.host : nil

        logger.debug("Connecting to NTS-KE server at \(config.host):\(config.port)")
        let channel = try await ClientBootstrap(group: self.group)
            .connect(host: config.host, port: config.port) { channel in
                channel.eventLoop.makeCompletedFuture {
                    try channel.pipeline.syncOperations.addHandler(
                        NIOSSLClientHandler(context: self.sslContext, serverHostname: hostname)
                    )
                    try channel.pipeline.syncOperations.addHandler(
                        NTSClientHandler(logger: logger, alpns: config.tlsConfig.applicationProtocols)
                    )
                    return try NIOAsyncChannel<[NTSRecord], [NTSRecord]>(wrappingChannelSynchronously: channel)
                }

            }

        return try await channel.executeThenClose { inbound, outbound in
            guard let address = channel.channel.remoteAddress else {
                throw NTSClientErrors.NoRemoteAddress()
            }
            try await outbound.write(processor.buildRequest())
            let response = try await self.awaitResponse(inbound)

            let result = processor.handleResponse(response)
            guard case .success(let parameters) = result else {
                throw NTSClientErrors.NegotiationFailed(result: result)
            }
            let s2cKey = try await NTSNIOSSLKeyExporter(
                ntpVersion: parameters.selectedProtocol,
                aeadAlgorithm: parameters.aeadAlgorithm,
                keyType: .serverToClient
            ).exportKey(channel: channel.channel)
            let c2sKey = try await NTSNIOSSLKeyExporter(
                ntpVersion: parameters.selectedProtocol,
                aeadAlgorithm: parameters.aeadAlgorithm,
                keyType: .clientToServer
            ).exportKey(channel: channel.channel)

            logger.debug("NTS-KE negotiation complete, received \(parameters.cookies.count) cookies")
            return NTSSession(
                parameters: parameters,
                clientToServerKey: c2sKey,
                serverToClientKey: s2cKey,
                ntsKeServerAddress: address
            )
        }
    }

    private func readResponse(_ inbound: NIOAsyncChannelInboundStream<[NTSRecord]>) async throws -> [NTSRecord] {
        for try await message in inbound {
            return message
        }
        throw NTSClientErrors.NoResponse()
    }

    private func awaitResponse(_ inbound: NIOAsyncChannelInboundStream<[NTSRecord]>) async throws -> [NTSRecord] {
        try await withThrowingTaskGroup(of: [NTSRecord].self) { group in
            group.addTask { try await self.readResponse(inbound) }
            group.addTask {
                try await Task.sleep(for: self.config.queryTimeout)
                throw NTSClientErrors.HandshakeTimeout()
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() else {
                throw NTSClientErrors.NoResponse()
            }
            return result
        }
    }
}

public protocol NTSClientError: Error, Equatable {}
public enum NTSClientErrors: Sendable {

    /// A remote address could not be resolved
    public struct NoRemoteAddress: NTSClientError {}

    /// No response was received from the NTS-KE service
    public struct NoResponse: NTSClientError {}

    /// NTS negotiation failed (e.g. mismatch in protocols)
    public struct NegotiationFailed: NTSClientError { public let result: NTSClientNegotiation }

    /// When an attempt to refill the NTS cookie store fails and none are available
    public struct NoCookiesAvailable: NTSClientError {}

    /// When a request reaches time out
    public struct HandshakeTimeout: NTSClientError {}
}
