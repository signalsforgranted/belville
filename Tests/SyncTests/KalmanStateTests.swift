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

import Testing

@testable import Sync

@Test func clockId() {
    let c = ClockId(0)
    let t = ClockId.next()
    #expect(t != c)
}
