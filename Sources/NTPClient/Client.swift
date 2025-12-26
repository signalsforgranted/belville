import Logging
import NIOCore
import NIOPosix
import NTP


/// NTP Client
///
///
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

extension NTPClient {
    
    // Perform a single query to the configured server(s)
    public func queryOnce() {
        let bootstrap = DatagramBootstrap(group: self.group)
    }
}
