import Logging
import NIOCore
import NIOPosix
import NTP

internal final class NTPClientHandler: ChannelDuplexHandler, Sendable {
    typealias InboundIn = AddressedEnvelope<ByteBuffer>
    typealias InboundOut = AddressedEnvelope<NTPv5Packet>
    typealias OutboundIn = AddressedEnvelope<NTPv5Packet>
    typealias OutboundOut = AddressedEnvelope<ByteBuffer>
    
    private let config: NTPClientConfiguration
    private let logger: Logger

    internal init(config: NTPClientConfiguration, logger: Logger) {
        self.config = config
        self.logger = logger
    }
    

}
