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

/// A random number generator.
///
/// Unfortunately the status and availability of a core library CSPRNG remains unclear. The
/// [swift-nio-ssh](https://github.com/apple/swift-nio-ssh) project uses this structure and its
/// authors state they are confident `SystemRandomNumberGenerator` is sufficient, however from what
/// has been found on the internet some concerns appear to remain. For the time being this is most
/// likely sufficient for our various use cases.
package struct RNG: RandomNumberGenerator {
    private var baseRNG: SystemRandomNumberGenerator

    package init() {
        #if canImport(Darwin) || os(Linux)
        self.baseRNG = SystemRandomNumberGenerator()
        #else
        fatalError("Platform does not have a supported CSPRNG")
        #endif
    }

    /// Return the next 64 bits of random data
    package mutating func next() -> UInt64 {
        self.baseRNG.next()
    }
}
