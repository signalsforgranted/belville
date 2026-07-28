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
import ServiceLifecycle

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

        logger.info("Starting NTS server on \(self.config.host):\(self.config.port)")
        let bootstrap = ServerBootstrap(group: self.group)
            .serverChannelOption(ChannelOptions.socket(SocketOptionLevel(SOL_SOCKET), SO_REUSEADDR), value: 1)
            .childChannelInitializer { channel in
                channel.pipeline.addHandler(NTSServerHandler(config: config, logger: logger))
            }
        let channel = try await bootstrap.bind(host: config.host, port: config.port).get()
        try await channel.closeFuture.get()
    }

    /// Stop the service
    ///
    /// - Note: This is currently synchronous as it appears asynchronous handling is only available
    ///         on macOS.
    public func stop() {
        do {
            try self.group.syncShutdownGracefully()
        } catch let e {
            self.logger.error("Error attempting to shutdown - \(e)")
        }
    }
}
