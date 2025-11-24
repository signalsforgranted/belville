import Foundation
import NIOCore
import NTP

private func fuzzInput(_ bytes: UnsafeRawBufferPointer) throws {
    let data = Data(bytes)
    var buffer = ByteBufferAllocator().buffer(capacity: data.count)
    buffer.writeBytes(data)
    let _ = buffer.readNTPv5Packet()
}

@_cdecl("LLVMFuzzerTestOneInput")
@MainActor
public func testOneInput(_ start: UnsafeRawPointer, _ count: Int) -> CInt {
    do {
        let bytes = UnsafeRawBufferPointer(start: start, count: count)
        let _ = try fuzzInput(bytes)
    } catch {
        return -1
    }
    return 0
}

#if !FUZZ
    @main
    enum NTPFuzzer {
        static func main() {
            print("This should be not executed outside of fuzzing context.")
            abort()
        }
    }
#endif
