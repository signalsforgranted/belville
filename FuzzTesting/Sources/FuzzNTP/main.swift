//============================================================================//
// This source file is part of the Belville project.
//
// Copyright 2025- the Belville authors.
// Licensed under Apache License v2.0.
//
// See LICENSE.txt for license information.
//
// SPDX-License-Identifier: Apache-2.0
//============================================================================//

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
