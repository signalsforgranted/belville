import Logging
import NIOCore
import NIOPosix
import NTP

/// Channel Handler
///
/// Handle packets and convert them to/from NTPPacket types.
internal final class NTPServerHandler: ChannelDuplexHandler, Sendable {
    typealias InboundIn = AddressedEnvelope<ByteBuffer>
    typealias InboundOut = AddressedEnvelope<NTPv5Packet>
    typealias OutboundIn = AddressedEnvelope<NTPv5Packet>
    typealias OutboundOut = AddressedEnvelope<ByteBuffer>

    private let config: NTPServerConfiguration
    private let processor: NTPServerProcessor
    private let logger: Logger

    internal init(config: NTPServerConfiguration) {
        self.config = config
        self.processor = NTPServerProcessor(config: config)
        // swift-log strongly discourages
        var logger = Logger(label: "\(String(describing: Self.self))")
        logger.logLevel = .trace
        self.logger = logger
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let request = unwrapInboundIn(data)
        let parsedRequest: NTPv5Packet
        do {
            parsedRequest = try NTPv5Parser.parsePacket(buffer: request.data)
        } catch {
            // TODO: Log & Metrics when packets fail to parse
            self.logger.warning("Parsing of packet failed")
            return
        }
        guard let response = self.processor.handleRequest(parsedRequest) else {
            logger.warning("Invalid request, skipping...")
            return
        }

        let envelope = AddressedEnvelope(remoteAddress: request.remoteAddress, data: response)
        context.fireChannelRead(wrapInboundOut(envelope))
    }

    func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        let response = unwrapOutboundIn(data)
        var responseBuffer = context.channel.allocator.buffer(capacity: 1024)
        do {
            try NTPEncoder.writePacket(response.data, to: &responseBuffer)
        } catch {
            self.logger.warning("Unable to write packet to buffeer")
            return
        }

        context
            .write(
                wrapOutboundOut(AddressedEnvelope(remoteAddress: response.remoteAddress, data: responseBuffer)),
                promise: promise
            )
        // TODO: Set transmit time here?

    }

    public func errorCaught(context: ChannelHandlerContext, error: any Error) {
        // TODO: Log
        context.close(promise: nil)
    }
}
