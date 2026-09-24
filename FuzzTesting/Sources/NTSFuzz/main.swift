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

import BelvilleFuzz
import NIOCore
import NTS

@_cdecl("LLVMFuzzerTestOneInput")
public func testOneInput(_ start: UnsafeRawPointer, _ count: Int) -> CInt {
    FuzzHarness.run(start, count) { buffer in
        guard let first = try? NTSParser.parse(buffer), first.count > 0 else { return }

        var wire = ByteBuffer()
        var stage: FuzzStage = .encode
        do {
            try NTSEncoder.writePacket(first, to: &wire)
            stage = .reparse
            let second = try NTSParser.parse(wire)
            stage = .compare
            guard first == second else {
                FuzzHarness.fail("Round trip changed the packet", buffer, wire)
            }
        } catch {
            FuzzHarness.fail("\(stage) failed: \(error)", buffer, wire)
        }
    }
}
