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
    private let group: MultiThreadedEventLoopGroup
    private let config: NTPClientConfiguration

    private let presetExtensions: [NTPExtension]?

    /// NTP version 5 introduces a padding extension type - this is done to make request packet sizes at least
    /// match response sizes, which acts as a mitigation towards certain types of DDoS attacks.
    public let defaultPadding: Int = 160

    /// The specific draft version of NTP version 5 we support
    public let supportedV5Draft: String = "draft-ietf-ntp-ntpv5-07"

    public init(logger: Logger, config: NTPClientConfiguration) {
        self.logger = logger
        self.config = config
        self.group = MultiThreadedEventLoopGroup(numberOfThreads: config.maxThreads)
        self.presetExtensions = nil
    }

    /// For clients most of values we declare in extensions are fixed values, usually 0.
    /// So to save recomputation on every single request, pre-define them.
    ///
    /// - Returns: a list with extensions
    func setupV5Extensions() -> [NTPExtension] {
        [
            NTPExtension.padding(self.defaultPadding),
            NTPExtension.serverInformation(NTPv5ServerInformation(rawValue: 0)),
            NTPExtension.draftIdentification(self.supportedV5Draft),
        ]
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
                channel.pipeline.addHandler(NTPClientHandler(config: config, logger: logger))
            }

        let channel: NIOAsyncChannel<NTPClientHandler.InboundOut, NTPClientHandler.OutboundIn> =
            try await bootstrap.connect(
                host: config.server.host,
                port: config.server.port
            ) { channel in
                channel.eventLoop.makeCompletedFuture {
                    try NIOAsyncChannel<NTPClientHandler.InboundOut, NTPClientHandler.OutboundIn>(
                        wrappingChannelSynchronously: channel
                    )
                }
            }
        return try await channel.executeThenClose { inbound, outbound in
            self.logger.debug("Sending time request to \(config.server.host):\(config.server.port)")

            var request = NTPv5Packet.default
            request.clientCookie = clientCookie
            request.extensions = setupV5Extensions()

            let remoteAddress = try SocketAddress.makeAddressResolvingHost(config.server.host, port: config.server.port)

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

}

public protocol NTPClientError: Error, Equatable {}

public enum NTPClientErrors: Sendable {

    /// We're unable to get time from the local clock
    public struct unableToAcquireLocalClock: NTPClientError {}

    /// When the client receives an insufficient amount of data in response
    public struct notEnoughBytes: NTPClientError {}
}
