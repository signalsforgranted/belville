import Clock
import Logging
import NIOCore
import NIOPosix
import NTP

/// NTP Client
///
///
/// - Note: Much of this code is inspired by Apple's [swift-ntp](https://github.com/apple/swift-ntp) library,
///         to maintain some sort of interoperability.
public struct NTPClient: Sendable {
    private let logger: Logger
    private let group: MultiThreadedEventLoopGroup
    private let config: NTPClientConfiguration

    public init(logger: Logger, config: NTPClientConfiguration) {
        self.logger = logger
        self.config = config
        self.group = MultiThreadedEventLoopGroup(numberOfThreads: config.maxThreads)
    }
}

@available(macOS 10.15, *)
extension NTPClient {

    func getResponseFromStream(
        _ inbound: NIOAsyncChannelInboundStream<AddressedEnvelope<NTPv5Packet>>,
        txTimestamp: Clock.TimeSpec
    ) async throws -> NTPv5Packet {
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

        // TODO: return rx and tx timestamps as well

        return response.data
    }

    /// Perform a single query to the configured server(s)
    /// - Returns:
    /// - Throws:
    public func queryOnce() async throws -> NTPv5Packet {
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
            var txTimestamp = Clock.TimeSpec()
            self.logger.debug("Sending time request to \(config.server.host):\(config.server.port)")
            // TODO: Extensions, defined by configuration
            let request = NTPv5Packet.default
            let remoteAddress = try SocketAddress.makeAddressResolvingHost(config.server.host, port: config.server.port)
            guard Clock.sys_clock_gettime(Clock.monotonic, &txTimestamp) == 0 else {
                self.logger.error("Unable to get local system time!")
                throw NTPClientErrors.unableToAcquireLocalClock()
            }
            try await outbound.write(AddressedEnvelope(remoteAddress: remoteAddress, data: request))
            return try await self.getResponseFromStream(inbound, txTimestamp: txTimestamp)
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
