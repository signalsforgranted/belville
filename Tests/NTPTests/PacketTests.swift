import Foundation
import NIOCore
import Testing

@testable import NTP

// Fixture files (packets either generated synthetically or captured from
// packet captures from other implementations live in a "Fixtures" subdirectory,
// which we then declare in Package.swift for inclusion, and then here can access
// to perform various tests.
func loadFixture(fileName: String, type: String = "bin") throws -> ByteBuffer {
    let url = URL(
        fileURLWithPath: Bundle.module.path(
            forResource: fileName,
            ofType: type,
            inDirectory: "Fixtures"
        )!
    )
    let data = try Data(contentsOf: url)
    var buffer = ByteBufferAllocator().buffer(capacity: data.count)
    buffer.writeBytes(data)
    return buffer
}

@Test func testRequestPacket() async throws {
    let req = try loadFixture(fileName: "ntp5-exp_req")
    #expect(req.readableBytes == 244)
}
