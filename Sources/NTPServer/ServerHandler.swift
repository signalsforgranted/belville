import NIOCore
import NIOPosix
import NTP

/// Channel Handler
///
/// Handle packets and convert them to/from NTPPacket types.
internal final class NTPServerHandler: ChannelDuplexHandler, Sendable {
    typealias InboundIn = AddressedEnvelope<ByteBuffer>
    typealias InboundOut = NTPv5Packet
    typealias OutboundIn = NTPv5Packet
    typealias OutboundOut = AddressedEnvelope<ByteBuffer>

    private let config: NTPServerConfiguration
    private let processor: NTPServerProcessor

    internal init(config: NTPServerConfiguration) {
        self.config = config
        self.processor = NTPServerProcessor(config: config)
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let request = unwrapInboundIn(data)
        let parsedRequest: NTPv5Packet
        do {
            parsedRequest = try NTPv5Parser.parsePacket(buffer: request.data)
        } catch {
            // TODO: Log & Metrics when packets fail to parse
            return
        }

        guard let response = self.processor.handleRequest(parsedRequest) else {
            // TODO: Log & Metrics when response is nil (i.e. request appears invalid)
            // TODO: Maybe throw instead of nil here?
            return
        }

        context.fireChannelRead(wrapInboundOut(response))
    }

    func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        let responsePacket = unwrapOutboundIn(data)
        var responseBuffer = context.channel.allocator.buffer(capacity: 1024)
        do {
            try NTPEncoder.writePacket(responsePacket, to: &responseBuffer)
        } catch {
            // TODO: Log & Metrics when packets fail to encode
            return
        }

        guard let client = context.remoteAddress else {
            return
        }

        context.write(wrapOutboundOut(AddressedEnvelope(remoteAddress: client, data: responseBuffer)), promise: promise)
        // TODO: Set transmit time here?
        // TODO: Encode packet here

    }

    public func errorCaught(context: ChannelHandlerContext, error: any Error) {
        // TODO: Log
        context.close(promise: nil)
    }
}
