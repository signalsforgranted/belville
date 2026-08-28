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
import ServiceLifecycle

/// An Network Time Security Key Establishment (NTS-KE) server.
public struct NTSServer: Service {
    public let config: NTSServerConfiguration
    private let logger: Logger
    private let group: MultiThreadedEventLoopGroup

    public init(config: NTSServerConfiguration, logger: Logger) {
        self.config = config
        self.logger = logger
        self.group = MultiThreadedEventLoopGroup(numberOfThreads: config.maxThreads)

    }
}

extension NTSServer {

    /// Start the NTS service
    public func run() async throws {
        let config = self.config
        let logger = self.logger
        let sslContext = try NIOSSLContext(configuration: config.tlsConfig)

        logger.info("Starting NTS-KE server on \(self.config.host):\(self.config.port)")
        let server = try await ServerBootstrap(group: self.group)
            .serverChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .bind(host: config.host, port: config.port) { channel in
                channel.eventLoop.makeCompletedFuture {
                    try channel.pipeline.syncOperations.addHandler(NIOSSLServerHandler(context: sslContext))
                    try channel.pipeline.syncOperations.addHandler(
                        NTSServerHandler(logger: logger, processor: NTSServerProcessor(config: config))
                    )
                    return try NIOAsyncChannel<[NTSRecord], [NTSRecord]>(wrappingChannelSynchronously: channel)
                }
            }

        do {
            try await withThrowingDiscardingTaskGroup { group in
                try await server.executeThenClose { inbound in
                    for try await connection in inbound.cancelOnGracefulShutdown() {
                        group.addTask {
                            do {
                                try await connection.executeThenClose { connectionInbound, connectionOutbound in
                                    // NTS-KE is a single-shot exchange; NTSServerHandler handles the full
                                    // request/response cycle itself and write the response directly,
                                    // so this loop only needs to track the connection's lifecycle.
                                    for try await _ in connectionInbound.cancelOnGracefulShutdown() {}
                                }
                            } catch {
                                logger.warning("NTS-KE connection failed - \(error)")
                            }
                        }
                    }
                }
            }
        } catch {
            try? await self.group.shutdownGracefully()
            throw error
        }
        try await self.group.shutdownGracefully()
    }
}
