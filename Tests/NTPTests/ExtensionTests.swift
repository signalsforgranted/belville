import Foundation
import NIOCore
import Testing

@testable import NTP

@Test func testPaddingExtension() async throws {
    let packet = NTPv5Packet(
        li: .unknown,
        version: 5,
        mode: .request,
        stratum: 0,
        poll: 0,
        precision: 0,
        rootDelay: 0,
        rootDispersion: 0,
        timescale: .UT1,
        era: 0,
        flags: NTPv5Flags([]),
        serverCookie: 0,
        clientCookie: 0,
        receiveTimestamp: 0,
        transmitTimestamp: 0,
        extensions: [NTPExtension.padding(20)]
    )
    var buffer = ByteBufferAllocator().buffer(capacity: 1024)
    try NTPEncoder.writePacket(packet, to: &buffer)
    #expect(buffer.readableBytes == 70)
}
