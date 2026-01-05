import NIOCore
import Testing

@testable import NTP

@Test func testEncoding() async throws {
    let packet = NTPv5Packet(
        leapIndicator: .unknown,
        version: 5,
        mode: .request,
        stratum: 0,
        poll: 0,
        precision: 0,
        rootDelay: Time32(0),
        rootDispersion: Time32(0),
        timescale: .UTC,
        era: 0,
        flags: NTPv5Flags([.interleaved]),
        serverCookie: 0,
        clientCookie: 0,
        receiveTimestamp: Timestamp64(0),
        transmitTimestamp: Timestamp64(0),
        extensions: []
    )
    var buffer = ByteBufferAllocator().buffer(capacity: 1024)
    try NTPEncoder.writePacket(packet, to: &buffer)
    #expect(buffer.readableBytes == 48)

    let parsed = try NTPParser.parseV5(buffer)
    #expect(parsed == packet)
}
