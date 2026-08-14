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
    private let upstreamSource: (any UpstreamSyncSource)?

    // TODO: Is this necessary?
    public init(config: NTPServerConfiguration, logger: Logger, upstreamSource: (any UpstreamSyncSource)? = nil) {
        self.config = config
        self.logger = logger
        self.upstreamSource = upstreamSource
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
        // TODO: NTPv4 and reference ID support
        if config.supportedVersion == 4 {

        } else if config.supportedVersion == 5 {

        }

        self.referenceId = [0]

    }
}

extension NTPServer {

    /// Start the NTP service and serve requests
    ///
    /// - Throws: When bootstrap fails, for example configuration failure
    public func run() async throws {
        let config = self.config
        let logger = self.logger
        let processor = NTPServerProcessor(config: config, upstreamSource: self.upstreamSource)

        self.logger.info("Starting server on \(self.config.host):\(self.config.port)")
        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                for eventLoop in self.group.makeIterator() {
                    group.addTask {
                        let bootstrap = DatagramBootstrap(group: eventLoop)
                            // Enable SO_REUSEADDR and SO_REUSEPORT so that multiple handlers can listen in.
                            // This is not perfect, a client which consistently uses the same source port and IP
                            // will always (at least on Linux) hit the same handler.
                            .channelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
                            .channelOption(ChannelOptions.socketOption(.init(rawValue: SO_REUSEPORT)), value: 1)
                            .channelInitializer { channel in
                                channel.pipeline.addHandler(NTPServerHandler(logger: logger))
                            }
                        let asyncChannel:
                            NIOAsyncChannel<
                                AddressedEnvelope<NTPResultPacket<NTPv5Packet>>,
                                AddressedEnvelope<NTPResultPacket<NTPv5Packet>>
                            > = try await bootstrap.bind(host: config.host, port: config.port) { channel in
                                channel.eventLoop.makeCompletedFuture {
                                    try NIOAsyncChannel(wrappingChannelSynchronously: channel)
                                }
                            }
                        try await asyncChannel.executeThenClose { inbound, outbound in
                            for try await request in inbound.cancelOnGracefulShutdown() {
                                guard let response = await processor.handleRequest(request.data.packet) else {
                                    logger.warning("Invalid request, ignoring...")
                                    continue
                                }
                                try await outbound.write(
                                    AddressedEnvelope(
                                        remoteAddress: request.remoteAddress,
                                        data: NTPResultPacket(packet: response, associatedData: nil)
                                    )
                                )
                            }

                        }
                    }
                }
                try await group.waitForAll()
            }
        } catch {
            try? await self.group.shutdownGracefully()
            throw error
        }
        try await self.group.shutdownGracefully()
    }

}
