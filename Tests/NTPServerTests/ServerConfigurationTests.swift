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

import Configuration
import NTP
import Testing

@testable import NTPServer

struct NTPServerConfigurationTests {
    func boilerPlateProvider() -> MutableInMemoryProvider {
        MutableInMemoryProvider(initialValues: [
            "ntp_server.host": "localhost",
            "ntp_server.port": 123,
            "ntp_server.stratum": 1,
            "ntp_server.supported_version": 5,
            "ntp_server.supported_timescale": "UTC",
        ])
    }

    @Test("invalid stratum are not supported")
    func invalidStratum() throws {
        #expect(throws: NTPServerConfigurationErrors.InvalidStratum.self) {
            let provider = boilerPlateProvider()
            provider.setValue(430, forKey: "ntp_server.stratum")
            let config = ConfigReader(provider: provider)
            let _ = try NTPServerConfiguration(config: config)
        }
    }
}
