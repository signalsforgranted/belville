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
import NTS

/// NTP Server Configuration
///
/// For certain types, the type which matches the use is preferred so that values can be used
/// without later conversion or coercion.
///
/// When using `Configuration` to set values, all camel case keys should directly transpose to
/// snake case, e.g. `someValue` is always `some_value`.
public struct NTPServerConfiguration: Sendable {

    /// Network interface to listen to queries
    public let host: String

    /// UDP port to listen to queries
    public let port: Int

    /// Enabled protocol versions
    public let enabledVersions: Set<UInt8>

    /// NTPv5 Timescale
    public let timescale: NTPv5Timescale

    /// The stratum transmitted to clients
    ///
    /// This value is only used when ``localStratum`` is `true`, which will default `stratum` to 1,
    /// but can be set to any other valid number, intended for experiments and testing. Otherwise
    /// with an upstream, the stratum value is the system peer, plus one.
    public let stratum: UInt8

    /// Whether this server's clock is disciplined from something else other than NTP, when no
    /// NTP upstream is configured.
    public let localStratum: Bool

    /// The dispersion (uncertainty) the server claims for its own clock when transmitting time from
    /// a non-NTP source when ``localStratum`` is set.
    public let localStratumDispersion: NTPDuration

    /// Minimum polling interval advertised to clients, represented as a log2 value in seconds
    ///
    /// The default of 6 advertises 2^6, or 64 seconds. A value of 127 tells clients politely not
    /// to send any further requests.
    ///
    /// - Note: This is not the same unit as a client endpoints `pollInterval`, which is a plain
    ///         number of seconds.
    public let pollingInterval: Int8

    /// Largest root dispersion we will still announce alongside synchronisation
    ///
    /// It can take a little bit of time for frequency estimates to settle. Announcing
    /// synchronisation next to a large number tells clients to trust time we don't have sufficient
    /// data on, so under the bound we report unsynchronised instead.
    public let maximumDispersion: NTPDuration

    public let maxThreads: Int

    /// NTS cookie key for performing encryption and authentication
    let cookieKey: NTSCookieKey?

    // TODO: Add more options:
    // * MAC Extension

    /// - Parameters:
    ///    - config: A `ConfigReader` with all required values set
    ///    - cookieKey: NTS key matching that of the NTS-KE service
    public init(config: ConfigReader, cookieKey: NTSCookieKey? = nil) throws {
        self.host = config.string(forKey: "ntp_server.host", default: "::")
        self.port = config.int(forKey: "ntp_server.port", default: 123)
        let configuredVersions = config.intArray(forKey: "ntp_server.enabled_versions", default: [4, 5])
        guard !configuredVersions.isEmpty, configuredVersions.allSatisfy({ $0 == 4 || $0 == 5 }) else {
            throw NTPServerConfigurationErrors.InvalidEnabledVersion()
        }
        self.enabledVersions = Set(configuredVersions.map { UInt8($0) })
        self.timescale = try NTPv5Timescale(
            timescale: config.string(forKey: "ntp_server.timescale", default: "UTC")
        )

        let localStratum = config.bool(forKey: "ntp_server.local_stratum", default: false)
        let explicitStratum = config.int(forKey: "ntp_server.stratum")
        let stratum = explicitStratum ?? (localStratum ? 1 : 0)
        guard (0...255).contains(stratum) else {
            throw NTPServerConfigurationErrors.InvalidStratum()
        }
        self.stratum = UInt8(stratum)
        self.localStratum = localStratum

        self.maxThreads = (config.int(forKey: "ntp_server.max_threads", default: 1))

        let localStratumDispersion = config.double(forKey: "ntp_server.local_stratum_dispersion", default: 0.01)
        guard localStratumDispersion.isFinite, localStratumDispersion >= 0 else {
            throw NTPServerConfigurationErrors.InvalidLocalStratumDispersion()
        }
        self.localStratumDispersion = NTPDuration(seconds: localStratumDispersion)
        self.maximumDispersion = NTPDuration(
            seconds: config.double(forKey: "ntp_server.max_dispersion", default: 1.0)
        )

        let pollingInterval = config.int(forKey: "ntp_server.min_poll", default: 6)
        if pollingInterval > 127 || pollingInterval < 0 {
            throw NTPServerConfigurationErrors.InvalidPollingInterval()
        }
        self.pollingInterval = Int8(pollingInterval)
        self.cookieKey = cookieKey
    }
}

extension NTPServerConfiguration {
    /// NTS-KE protocols to support, matching the NTP versions this server answers
    public static func ntsProtocols(enabledVersions: Set<UInt8>, timescale: NTPv5Timescale) -> [NTSNPN] {
        var protocols: [NTSNPN] = []
        if enabledVersions.contains(5) { protocols.append(.NTPv5Draft) }
        if enabledVersions.contains(4), timescale == .UTC { protocols.append(.NTPv4) }
        return protocols
    }
}

public protocol NTPServerConfigurationError: Error, Equatable {}

/// All errors when handling configuration
public enum NTPServerConfigurationErrors: Sendable {

    /// Stratum is out of range.
    public struct InvalidStratum: NTPServerConfigurationError {}

    /// Local dispersion value is not valid.
    public struct InvalidLocalStratumDispersion: NTPServerConfigurationError {}

    /// Polling interval is out of range - i.e. lower than 0 or higher than 127.
    public struct InvalidPollingInterval: NTPServerConfigurationError {}

    /// Configuration either was an unsupported version of NTP, or none supplied
    public struct InvalidEnabledVersion: NTPServerConfigurationError {}
}
