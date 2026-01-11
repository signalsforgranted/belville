import NIOCore
import Testing

@testable import NTP

@Test func testV5Encoding() throws {
    let packet = NTPv5Packet.default
    var buffer = ByteBufferAllocator().buffer(capacity: 1024)
    try NTPEncoder.writePacket(packet, to: &buffer)
    #expect(buffer.readableBytes == 48)

    let parsed = try NTPParser.parseV5(buffer)
    #expect(parsed == packet)
}

@Test func testV4Encoding() throws {
    let packet = NTPv4Packet.default
    var buffer = ByteBufferAllocator().buffer(capacity: 1024)
    try NTPEncoder.writePacket(packet, to: &buffer)
    
    let parsed = try NTPParser.parseV4(buffer)
    #expect(parsed == packet)
}
