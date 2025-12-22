import Foundation
import NIOCore
import Testing

@testable import NTP

// Fixture files (packets either generated synthetically or captured from
// packet captures from other implementations live in a "Fixtures" subdirectory,
// which we then declare in Package.swift for inclusion, and then here can access
// to perform various tests.
func loadFixture(fileName: String, type: String = "bin") throws -> Data {
    let url = URL(
        fileURLWithPath: Bundle.module.path(
            forResource: fileName,
            ofType: type,
            inDirectory: "Fixtures"
        )!
    )
    let data = try Data(contentsOf: url)
    return data
}

@Test func testRequestPacket() async throws {
    let req = try loadFixture(fileName: "ntp5-exp_req")
    #expect(req.count == 244)
    var buffer = ByteBufferAllocator().buffer(capacity: req.count)
    buffer.writeBytes(req)
    var packet: NTPv5Packet
    do {
        packet = try NTPv5Parser.parsePacket(buffer: buffer)
    } catch {
        Issue.record("Failed to parse packet")
        return
    }
    #expect(packet.version == 5)
    #expect(packet.mode == .request)
    #expect(!packet.flags.contains(.synchronized))
    #expect(packet.receiveTimestamp == Timestamp64(0))
    #expect(packet.extensions![0] == .serverInformation(NTPv5ServerInformation(rawValue: 0)))
    let draftVersion = "draft-ietf-ntp-ntpv5-07"
    #expect(packet.extensions![4] == .draftIdentification(draftVersion))
}
