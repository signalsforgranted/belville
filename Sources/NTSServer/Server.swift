import Logging
import NIOCore
import NIOPosix
import NTS

public struct NTSServer {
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

    public func start() throws {

    }

    public func stop() {
        do {
            try self.group.syncShutdownGracefully()
        } catch let e {
            self.logger.error("Error attempting to shutdown - \(e)")
        }
    }
}
