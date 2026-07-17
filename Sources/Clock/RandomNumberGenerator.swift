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

/// A random number generator.
///
/// Unfortunately even now it's still unclear about the status and availability of a core library
/// CSPRNG. The [swift-nio-ssh](https://github.com/apple/swift-nio-ssh) project uses this structure
/// and make claims that they feel confident that `SystemRandomNumberGenerator` is sufficient, however
/// from what has been found on the internet some concerns appear to remain. For the time being this
/// is most likely sufficient.
package struct RNG: RandomNumberGenerator {
    private var baseRNG: SystemRandomNumberGenerator

    package init() {
        #if canImport(Darwin) || os(Linux) || os(Android)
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
