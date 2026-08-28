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
import NTP

private func fuzzInput(_ bytes: UnsafeRawBufferPointer, _ count: Int) throws {
    var buffer = ByteBufferAllocator().buffer(capacity: count)
    buffer.writeBytes(bytes)
    let _ = try NTPParser.parseV5(buffer)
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
