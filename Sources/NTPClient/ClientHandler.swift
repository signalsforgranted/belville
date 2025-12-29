import Clock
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

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let request = unwrapInboundIn(data)
        self.logger.trace("Received request from \(request.remoteAddress)")
        var parsedRequest: NTPv5Packet
        do {
            parsedRequest = try NTPv5Parser.parsePacket(buffer: request.data)
        } catch {
            // TODO: Log & Metrics when packets fail to parse
            self.logger.warning("Parsing of packet failed")
            return
        }

        // TODO: Make timestamp for receiving, pass it on
        context.fireChannelRead(
            self.wrapInboundOut(
                AddressedEnvelope(
                    remoteAddress: request.remoteAddress,
                    data: parsedRequest
                )
            )
        )
    }

    // TODO: Create transmit timestamp, pass to the context.write promise
    func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        let request = unwrapOutboundIn(data)
        var requestBuffer = context.channel.allocator.buffer(capacity: 1024)
        do {
            try NTPEncoder.writePacket(request.data, to: &requestBuffer)
        } catch {
            self.logger.warning("Unable to encode packet for request!")
            return
        }
        self.logger.trace("Sending packet to \(String(describing: context.remoteAddress))")
        context.writeAndFlush(
            wrapOutboundOut(AddressedEnvelope(remoteAddress: request.remoteAddress, data: requestBuffer)),
            promise: promise
        )
    }

}
