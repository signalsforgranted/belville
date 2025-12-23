import Logging
import NIOCore
import NIOPosix
import NTP

/// NTP Server
///
/// Handle the setup, teardown and running of networking for the server. For most use cases, this is
/// the user-friendly side of running a server with a given set of configuration.
public struct NTPServer: Sendable {
    public let config: NTPServerConfiguration
    private let logger: Logger
    private let group: MultiThreadedEventLoopGroup

    // TODO: Is this necessary?
    public init(config: NTPServerConfiguration) {
        self.config = config
        // swift-log discourages the use of libraries creating their own logging instances,
        // which we kind of agree. However, it's unclear if mandating loggers be set is also
        // a good idea in this situation.
        self.logger = Logger(label: "NTPServer")
        self.group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
    }
}

extension NTPServer {

    /// Start the NTP service
    public func start() throws {
        let config = self.config
        self.logger.info("Starting server on \(self.config.host):\(self.config.port)")
        let bootstrap = DatagramBootstrap(group: self.group)
            // We don't actually support multicast, so keeping this here is questionable
            .channelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .channelInitializer { channel in
                channel.pipeline.addHandler(NTPServerHandler(config: config))
            }

        let channel = try bootstrap.bind(host: config.host, port: config.port).wait()
        try channel.closeFuture.wait()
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
