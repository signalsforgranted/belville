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
import NTP
import ServiceLifecycle

/// NTP Server
///
/// Handle the setup, teardown and running of networking for the server. For most use cases, this is
/// the user-friendly side of running a server with a given set of configuration.
///
public struct NTPServer: Service {
    public let config: NTPServerConfiguration
    private let referenceId: [UInt8]?
    private let logger: Logger
    private let group: MultiThreadedEventLoopGroup

    // TODO: Is this necessary?
    public init(config: NTPServerConfiguration, logger: Logger) {
        self.config = config
        self.logger = logger
        self.group = MultiThreadedEventLoopGroup(numberOfThreads: config.maxThreads)

        // ## Reference Identifiers
        //
        // In NTPv4 this is either 32 bits comprising of:
        // * Up to 4 ASCII (uppercase) letters matching the non-NTP source (e.g. "GPS")
        // * IPv4 address (as a raw representation)
        // * First four octects of the MD5 of the IPv6 address
        //
        // In NTPv5, the reference ID is 120 bits sourced from either:
        // * The first 120 bits of an MD5 of a non-NTP time-source (if stratum 1)
        // * Random bunch of bits, if using NTP as an upstream (stratum > 1)
        if config.supportedVersion == 4 {

        } else if config.supportedVersion == 5 {

        }

        self.referenceId = [0]

    }
}

extension NTPServer {

    /// Start the NTP service
    public func run() async throws {
        let config = self.config
        let logger = self.logger

        self.logger.info("Starting server on \(self.config.host):\(self.config.port)")
        let bootstrap = DatagramBootstrap(group: self.group)
            // We don't actually support multicast, so keeping this here is questionable
            .channelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .channelInitializer { channel in
                channel.pipeline.addHandler(NTPServerHandler(config: config, logger: logger))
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
