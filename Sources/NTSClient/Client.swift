import Logging
import NIOCore
import NIOPosix
import NTS

///
public struct NTSClient: Sendable {
    private let logger: Logger
    private let group: MultiThreadedEventLoopGroup

}
