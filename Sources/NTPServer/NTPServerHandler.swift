import NIOCore
import NIOPosix

/// Channel Handler
///
/// Handle packets and convert them to/from NTPPacket types.
final class NTPServerHandler: ChannelDuplexHandler, Sendable {
    typealias InboundIn = AddressedEnvelope<ByteBuffer>
    typealias InboundOut = AddressedEnvelope<ByteBuffer>  // TODO: NTPPacket
    typealias OutboundIn = AddressedEnvelope<ByteBuffer>  // TODO: NTPPacket
    typealias OutboundOut = AddressedEnvelope<ByteBuffer>

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        var buffer = unwrapInboundIn(data)
        // TODO: Parse packet here
        dump(buffer)
    }

    func write(context: ChannelHandlerContext, data: NIOAny) {
        let datagram = self.unwrapOutboundIn(data)
        // TODO: Encode packet here
    }

    public func errorCaught(context: ChannelHandlerContext, error: any Error) {
        // TODO: Log
        context.close(promise: nil)
    }
}
