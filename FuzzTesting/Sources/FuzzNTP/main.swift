import NIOCore
import NTP

private func fuzzInput(_ bytes: UnsafeRawBufferPointer, _ count: Int) throws {
    var buffer = ByteBufferAllocator().buffer(capacity: count)
    buffer.writeBytes(bytes)
    let _ = try NTPv5Parser.parsePacket(buffer: buffer)
}

@_cdecl("LLVMFuzzerTestOneInput")
@MainActor
public func testOneInput(_ start: UnsafeRawPointer, _ count: Int) -> CInt {
    do {
        let bytes = UnsafeRawBufferPointer(start: start, count: count)
        let _ = try fuzzInput(bytes, count)
    } catch {
        return -1
    }
    return 0
}
