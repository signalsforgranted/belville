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

import Configuration
import NTP
import Testing

@testable import NTPClient

struct PPSEndpointTests {
    func endpoint(_ values: [AbsoluteConfigKey: ConfigValue]) throws -> PPSEndpoint? {
        try PPSEndpoint(config: ConfigReader(provider: InMemoryProvider(values: values)))
    }

    @Test("Reference ID values are set correctly")
    func referenceId() throws {
        let unset = try endpoint(["device": "/dev/pps0"])
        #expect(unset?.referenceId == ReferenceId.encode("PPS"), "Defaults to PPS")

        let gps = try endpoint(["device": "/dev/pps0", "reference_id": "GAL"])
        #expect(gps?.referenceId == ReferenceId.encode("GAL"), "Override works")

        #expect(throws: NTPClientConfigurationErrors.InvalidReferenceId.self, "Invalid reference ID") {
            try endpoint(["device": "/dev/pps0", "reference_id": "TOOLONG"])
        }
    }
}
