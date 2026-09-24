//────────────────────────────────────────────────────────────────────────────────────────────────//
//  ┌────────────────┐
//  │   11  12  1    │  This source file is part of the Belville Project.
//  │  10    |    2  │  Copyright 2025- the Belville authors.
//  │  9     @ -- 3  │
//  │   8        4   │  Licensed under Apache License v2.0.
//  │    7  6  5     │
//  └────────────────┘
// SPDX-License-Identifier: Apache-2.0
//────────────────────────────────────────────────────────────────────────────────────────────────//

import NIOCore

#if os(macOS)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#else
#error("Unsupported platform!")
#endif

/// When dog-food fuzzing, the various stages of grie^H^H^H^Hfuzzing
public enum FuzzStage {
    /// Payload being encoded
    case encode
    /// Encoded being decoded
    case reparse
    /// Comparison between first and decoded
    case compare
}

/// Run and catch fuzzing errors
///
/// libFuzzer inside of Swift appears to swallow certain types of aborts, meaning that the corpus
/// becomes updated with good points in time for fuzzer state, but, the next immediate crash is not
/// written out, leaving us in a state where the crash cannot easily be found. This does some
/// wrapping, waiting for `SIGTRAP` and then writing the last input out to file.
public struct FuzzHarness {

    fileprivate nonisolated(unsafe) static var isConfigured = false
    fileprivate nonisolated(unsafe) static var input: UnsafeRawPointer? = nil
    fileprivate nonisolated(unsafe) static var count = 0
    fileprivate nonisolated(unsafe) static var fd: Int32 = -1
    fileprivate nonisolated(unsafe) static var path: UnsafeMutablePointer<CChar>? = nil

    /// Run a single fuzz input.
    ///
    /// - Parameters:
    ///   - start: Address of the input, as provided by libFuzzer
    ///   - count: Length in bytes of the input
    ///   - body: The parser under test, taking the bytes as input
    /// - Returns: Always 0 as anything else would tell libFuzzer to discard.
    public static func run(
        _ start: UnsafeRawPointer,
        _ count: Int,
        _ body: (ByteBuffer) throws -> Void
    ) -> CInt {
        if !self.isConfigured { configure() }
        Self.input = start
        Self.count = count
        defer { Self.input = nil }
        var buffer = ByteBufferAllocator().buffer(capacity: count)
        buffer.writeBytes(UnsafeRawBufferPointer(start: start, count: count))
        try? body(buffer)
        return 0
    }

    private static func configure() {
        self.isConfigured = true
        guard let prefix = getenv("FUZZ_RECORD_PATH") else { return }
        // Built up front: a signal handler must not allocate or format strings.
        self.path = strdup("\(String(cString: prefix)).\(getpid())")
        signal(SIGTRAP, onTrap)
    }

    /// Stop execution, and dump out buffers for diagnosis
    public static func fail(_ reason: String, _ input: ByteBuffer, _ wire: ByteBuffer) -> Never {
        preconditionFailure(
            """
            Round trip changed the data:

            Input:
            \(input.hexDump(format: .detailed))

            Re-encode:
            \(wire.hexDump(format: .detailed))
            """
        )
    }

}

private func onTrap(_ signal: Int32) {
    if let path = FuzzHarness.path, let input = FuzzHarness.input, FuzzHarness.count > 0 {
        let fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        if fd >= 0 { _ = write(fd, input, FuzzHarness.count) }
    }
    _exit(86)
}
