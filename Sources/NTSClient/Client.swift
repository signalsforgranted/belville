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

import Logging
import NIOCore
import NIOPosix
import NTS

///
public struct NTSClient: Sendable {
    private let logger: Logger
    private let group: MultiThreadedEventLoopGroup

}
