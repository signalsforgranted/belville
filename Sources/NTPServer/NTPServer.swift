import NIOCore
import NIOPosix

private final class NTPClientHandler: ChannelInboundHandler, Sendable {
    typealias InboundIn = AddressedEnvelope<ByteBuffer>
    typealias OutboundOut = AddressedEnvelope<ByteBuffer>

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        var buffer = unwrapInboundIn(data)
    }

    public func channelReadComplete(context: ChannelHandlerContext) {
        context.flush()
    }

    public func errorCaught(context: ChannelHandlerContext, error: any Error) {
        // TODO: Log
        context.close(promise: nil)
    }

}

/// NTP Server
///
/// Handle the setup, teardown and running of networking for the server.
public struct NTPServer {
    public let config: NTPServerConfiguration
    private let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
    private var bootstrap: DatagramBootstrap?
    private var channel: EventLoopFuture<Channel>?

    public init(config: NTPServerConfiguration) {
        self.config = config
    }
}

extension NTPServer {

    /// Start the NTP service
    public mutating func startServer() {
        self.bootstrap = DatagramBootstrap(group: self.group)
            .channelOption(ChannelOptions.socket(SocketOptionLevel(SOL_SOCKET), SO_REUSEADDR), value: 1)
            .channelInitializer { channel in
                channel.pipeline.addHandler(NTPClientHandler())
            }

        // TODO: Logging
        self.channel = self.bootstrap?.bind(host: self.config.host, port: self.config.port)
    }

    /// Stop the service
    ///
    /// - Note: This is currently synchronous as it appears asynchronous handling is only available
    ///         on macOS.
    public func stop() {
        do {
            try self.group.syncShutdownGracefully()
        } catch let error {
            // TODO: Handle error, log it
        }
    }

}
