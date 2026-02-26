import Logging
import NIOCore
import NIOPosix
import NTS

internal final class NTSServerHandler: ChannelInboundHandler, Sendable {
    typealias InboundIn = AddressedEnvelope<ByteBuffer>
    typealias InboundOut = AddressedEnvelope<[NTSRecord]>
    typealias OutboundIn = AddressedEnvelope<[NTSRecord]>
    typealias OutboundOut = AddressedEnvelope<ByteBuffer>

    private let config: NTSServerConfiguration
    private let processor: NTSServerProcessor
    private let logger: Logger

    internal init(config: NTSServerConfiguration, logger: Logger) {
        self.config = config
        self.processor = NTSServerProcessor(config: config)
        self.logger = logger
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let request = unwrapInboundIn(data)
        self.logger.trace("Received request from \(request.remoteAddress)")
    }
}
