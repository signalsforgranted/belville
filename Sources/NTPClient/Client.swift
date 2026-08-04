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

import Clock
import Logging
import NIOCore
import NIOPosix
import NTP
import ServiceLifecycle
import Sync

/// Responses from servers include the payload that came back, as well as information about the duration
///
public struct NTPClientResponse {

    /// Time the packet was transmitted
    public let txTimestamp: Clock.TimeSpec

    /// Time the packet was received
    public let rxTimestamp: Clock.TimeSpec

    /// Total delay based on local monotonic source
    public let roundTripDelay: NTPDuration

    /// Returned NTP packet
    public let data: NTPv5Packet

    public init(
        txTimestamp: Clock.TimeSpec,
        rxTimestamp: Clock.TimeSpec,
        roundTripDelay: NTPDuration,
        data: NTPv5Packet
    ) {
        self.txTimestamp = txTimestamp
        self.rxTimestamp = rxTimestamp
        self.roundTripDelay = roundTripDelay
        self.data = data
    }
}

/// NTP Client
///
///
/// - Note: Much of this code is inspired by Apple's [swift-ntp](https://github.com/apple/swift-ntp) library,
///         to maintain some sort of interoperability.
public struct NTPClient: Sendable {
    private let logger: Logger
    public let options: NTPClientOptions
    public let server: NTPServerEndpoint
    let processor: NTPClientProcessor
    private let group: MultiThreadedEventLoopGroup

    public init(logger: Logger, options: NTPClientOptions, server: NTPServerEndpoint) {
        self.logger = logger
        self.options = options
        self.server = server
        self.processor = NTPClientProcessor(options: options)
        self.group = MultiThreadedEventLoopGroup(numberOfThreads: options.maxThreads)
    }
}

extension NTPClient {

    func getResponseFromStream(
        _ inbound: NIOAsyncChannelInboundStream<AddressedEnvelope<NTPv5Packet>>,
        txTimestamp: Clock.TimeSpec,
        txMonotonic: Clock.TimeSpec
    ) async throws -> NTPClientResponse {
        var rxTimestamp = Clock.TimeSpec()
        var rxMonotonic = Clock.TimeSpec()
        guard Clock.sys_clock_gettime(Clock.realtime, &rxTimestamp) == 0,
            Clock.sys_clock_gettime(Clock.monotonic, &rxMonotonic) == 0
        else {
            self.logger.error("Unable to get local system time!")
            throw NTPClientErrors.unableToAcquireLocalClock()
        }
        var response: AddressedEnvelope<NTPv5Packet>?
        for try await message in inbound {
            response = message
            break
        }

        guard let response else {
            // TODO: Log/Metrics
            self.logger.error("Received insufficient data from the server!")
            throw NTPClientErrors.notEnoughBytes()
        }
        let roundTripDelay = NTPDuration(nanoseconds: Int64(rxMonotonic - txMonotonic))
        return NTPClientResponse(
            txTimestamp: txTimestamp,
            rxTimestamp: rxTimestamp,
            roundTripDelay: roundTripDelay,
            data: response.data
        )
    }

    /// Perform a single query to the configured server(s)
    ///
    /// - Returns: An ``NTPClientResponse`` on receiving a successful response
    /// - Throws: if local clock can't be acquired, or there is an error writing
    public func query(clientCookie: UInt64) async throws -> NTPClientResponse {
        // TODO: Timeout support
        let bootstrap = DatagramBootstrap(group: self.group)
            .channelInitializer { channel in
                channel.pipeline.addHandler(NTPClientHandler(logger: logger))
            }

        let channel: NIOAsyncChannel<NTPClientHandler.InboundOut, NTPClientHandler.OutboundIn> =
            try await bootstrap.connect(
                host: server.host,
                port: server.port
            ) { channel in
                channel.eventLoop.makeCompletedFuture {
                    try NIOAsyncChannel<NTPClientHandler.InboundOut, NTPClientHandler.OutboundIn>(
                        wrappingChannelSynchronously: channel
                    )
                }
            }
        return try await channel.executeThenClose { inbound, outbound in
            self.logger.debug("Sending time request to \(server.host):\(server.port)")
            let request = self.processor.buildV5Request(clientCookie: clientCookie)
            let remoteAddress = try SocketAddress.makeAddressResolvingHost(server.host, port: server.port)

            var txTimestamp = Clock.TimeSpec()
            var txMonotonic = Clock.TimeSpec()
            guard Clock.sys_clock_gettime(Clock.realtime, &txTimestamp) == 0,
                Clock.sys_clock_gettime(Clock.monotonic, &txMonotonic) == 0
            else {
                self.logger.error("Unable to get local system time!")
                throw NTPClientErrors.unableToAcquireLocalClock()
            }

            try await outbound.write(AddressedEnvelope(remoteAddress: remoteAddress, data: request))
            return try await self.getResponseFromStream(inbound, txTimestamp: txTimestamp, txMonotonic: txMonotonic)
        }
    }

    // TODO: Refactor a little
    public func synchroniser(setClock: Bool = false, sourceConfig: SourceConfig = .default) throws -> any Service {
        if setClock {
            return try makeSynchroniser(clock: SystemClock(), sourceConfig: sourceConfig)
        } else {
            return try makeSynchroniser(clock: QueryOnlyClock(wrapped: SystemClock()), sourceConfig: sourceConfig)
        }
    }

    private func makeSynchroniser<C: NTPClock>(clock: C, sourceConfig: SourceConfig) throws -> any Service {
        let controller = try KalmanClockController(
            clock: clock,
            synchronisationConfig: .default,
            kalmanConfig: KalmanConfig(),
            logger: self.logger
        )
        return NTPSynchroniser(
            client: self,
            controller: controller,
            logger: self.logger,
            sourceConfig: sourceConfig
        )
    }

}

public protocol NTPClientError: Error, Equatable {}

public enum NTPClientErrors: Sendable {

    /// We're unable to get time from the local clock
    public struct unableToAcquireLocalClock: NTPClientError {}

    /// When the client receives an insufficient amount of data in response
    public struct notEnoughBytes: NTPClientError {}
}
