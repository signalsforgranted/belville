import Clock
import Logging
import NIOCore
import NIOPosix
import NTP

/// AddressedTimeEnvelope shares much of the types used in AddressedEnvelope, but also included is a timestamp,
/// the value of which depends on the context of use.
// TODO: Share this with Server
internal struct AddressedTimedEnvelope<DataType: Sendable>: Sendable {
    public var remoteAddress: SocketAddress
    public var data: DataType
    public var timestamp: Clock.TimeSpec
    public var metadata: AddressedEnvelope<ByteBuffer>.Metadata?
    // TODO: Can we include metadata?

    public init(
        remoteAddress: SocketAddress,
        data: DataType,
        timestamp: Clock.TimeSpec,
        metadata: AddressedEnvelope<ByteBuffer>.Metadata?
    ) {
        self.remoteAddress = remoteAddress
        self.data = data
        self.timestamp = timestamp
        self.metadata = metadata
    }
}

internal final class NTPClientHandler: ChannelDuplexHandler, Sendable {
    typealias InboundIn = AddressedEnvelope<ByteBuffer>
    typealias InboundOut = AddressedTimedEnvelope<NTPv5Packet>
    typealias OutboundIn = AddressedTimedEnvelope<NTPv5Packet>
    typealias OutboundOut = AddressedEnvelope<ByteBuffer>

    private let config: NTPClientConfiguration
    private let logger: Logger

    internal init(config: NTPClientConfiguration, logger: Logger) {
        self.config = config
        self.logger = logger
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        var rxTimestamp = Clock.TimeSpec()
        guard Clock.sys_clock_gettime(Clock.realtime, &rxTimestamp) != 0 else {
            self.logger.error("Unable to get time from system clock!")
            return
        }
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

        // TODO: Pass rxTimestamp onwards, using an extended data type?
        context.fireChannelRead(
            self.wrapInboundOut(
                AddressedTimedEnvelope(
                    remoteAddress: request.remoteAddress,
                    data: parsedRequest,
                    timestamp: rxTimestamp,
                    metadata: request.metadata
                )
            )
        )
    }

    func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        let request = unwrapOutboundIn(data)
        var requestBuffer = context.channel.allocator.buffer(capacity: 1024)
        do {
            try NTPEncoder.writePacket(request.data, to: &requestBuffer)
        } catch {
            self.logger.warning("Unable to encode packet for request!")
            return
        }
        self.logger.trace("Sending packet to \(request.remoteAddress)")
        context.writeAndFlush(
            wrapOutboundOut(AddressedEnvelope(remoteAddress: request.remoteAddress, data: requestBuffer)),
            promise: promise
        )
    }

}
