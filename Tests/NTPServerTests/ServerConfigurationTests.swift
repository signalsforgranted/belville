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

    @Test("Invalid stratum are not supported")
    func invalidStratum() throws {
        #expect(throws: NTPServerConfigurationErrors.InvalidStratum.self) {
            let provider = boilerPlateProvider()
            provider.setValue(430, forKey: "ntp_server.stratum")
            let config = ConfigReader(provider: provider)
            let _ = try NTPServerConfiguration(config: config)
        }
    }

    @Test("Local stratum and its dispersion are read from configuration")
    func localStratumValues() throws {
        let provider = boilerPlateProvider()
        provider.setValue(true, forKey: "ntp_server.local_stratum")
        provider.setValue(0.25, forKey: "ntp_server.local_stratum_dispersion")
        let config = try NTPServerConfiguration(config: ConfigReader(provider: provider))
        #expect(config.localStratum)
        #expect(config.localStratumDispersion == NTPDuration(seconds: 0.25))
    }

    @Test("local stratum requires a stratum of 1 to 15")
    func invalidLocalStratum() throws {
        for stratum in [0, 16, 255] {
            #expect(throws: NTPServerConfigurationErrors.InvalidLocalStratum.self) {
                let provider = boilerPlateProvider()
                provider.setValue(ConfigValue(.int(stratum), isSecret: false), forKey: "ntp_server.stratum")
                provider.setValue(true, forKey: "ntp_server.local_stratum")
                let _ = try NTPServerConfiguration(config: ConfigReader(provider: provider))
            }
        }
    }
}
