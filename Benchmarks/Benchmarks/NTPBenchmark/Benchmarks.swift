import Benchmark
import Foundation
import NIOCore
import NTP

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

let benchmarks : @Sendable () -> Void = {
    Benchmark("Parsing") { benchmark, payload in
        try NTPv5Parser.parsePacket(buffer: payload)
    } setup: {
        let req = try loadFixture(fileName: "ntp5-exp_req")
        var buffer = ByteBufferAllocator().buffer(capacity: req.count)
        buffer.writeBytes(req)
        return buffer
    }
}
