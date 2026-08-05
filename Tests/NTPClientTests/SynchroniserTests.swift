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

@testable import NTPClient

struct SynchroniserTests {

    final class TestQuerier: NTPQuerier, @unchecked Sendable {

        var responses: [Result<NTPClientResponse, any Error>] = []
        private(set) var callCount = 0

        func query(clientCookie: UInt64) async throws -> NTPClientResponse {
            defer { callCount += 1 }
            guard !responses.isEmpty else {
                fatalError("TestQuerier called with no configured response(s)!")
            }
            return try responses[min(callCount, responses.count - 1)].get()
        }
    }

}
