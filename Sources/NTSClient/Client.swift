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
import NIOSSL
import NTS

///
public struct NTSClient: Sendable {
    public let config: NTSClientConfiguration
    private let logger: Logger
    public let group: MultiThreadedEventLoopGroup
    private let sslContext: NIOSSLContext

    public init(config: NTSClientConfiguration, logger: Logger) throws {
        self.config = config
        self.logger = logger
        self.group = MultiThreadedEventLoopGroup(numberOfThreads: config.maxThreads)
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
            // TODO: Time out support - A server which complete a TLS handshake but sends nothing
            //       can leave us hanging around forever :[
            var response: [NTSRecord]?
            for try await message in inbound {
                response = message
                break
            }
            guard let response else { throw NTSClientErrors.NoResponse() }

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
}

public protocol NTSClientError: Error, Equatable {}
public enum NTSClientErrors: Sendable {

    /// A remote address could not be resolved
    public struct NoRemoteAddress: NTSClientError {}

    /// No response was received from the NTS-KE service
    public struct NoResponse: NTSClientError {}

    /// NTS negotiation failed (e.g. mismatch in protocols)
    public struct NegotiationFailed: NTSClientError { public let result: NTSClientNegotiation }

    /// When an attempt to refill the cookie jar fails and none are available
    public struct NoCookiesAvailable: NTSClientError {}
}
