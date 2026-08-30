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

    /// Supported protocol versions
    public let supportedVersion: Int

    /// NTPv5: Supported timescales
    public let supportedTimescale: NTPv5Timescale

    /// The stratum transmitted to clients
    ///
    /// For servers which are synchronised from a non-NTP source (like GPS), this should be set to
    /// 1. When using another NTP source it should be one number higher than the upstream, up to 15.
    /// Servers reporting a stratum 15 - 255 can be configured, but clients should not synchronise
    /// with them.
    public let stratum: UInt8

    /// Whether this server's clock is disciplined by a stratum 1 source (e.g. GNSS, PPS) and thus
    /// may be served as a reference even with no NTP source.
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
        let supportedVersion = config.int(forKey: "ntp_server.supported_version", default: 5)
        guard supportedVersion == 5 else {  // TODO: Change when NTPv4 support comes
            throw NTPServerConfigurationErrors.UnsupportedVersion()
        }
        self.supportedVersion = supportedVersion
        self.supportedTimescale = try NTPv5Timescale(
            timescale: config.string(forKey: "ntp_server.supported_timescale", default: "UTC")
        )
        let stratum = config.int(forKey: "ntp_server.stratum", default: 0)
        // TODO: Warn when value is > 15 && < 255
        guard (0...255).contains(stratum) else {
            throw NTPServerConfigurationErrors.InvalidStratum()
        }
        self.stratum = UInt8(stratum)

        let localStratum = config.bool(forKey: "ntp_server.local_stratum", default: false)
        if localStratum, !(1...15).contains(stratum) {
            throw NTPServerConfigurationErrors.InvalidLocalStratum()
        }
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

public protocol NTPServerConfigurationError: Error, Equatable {}

/// All errors when handling configuration
public enum NTPServerConfigurationErrors: Sendable {

    /// Stratum is out of range.
    public struct InvalidStratum: NTPServerConfigurationError {}

    /// Local stratum is set but the stratum number is out of range (> 15).
    public struct InvalidLocalStratum: NTPServerConfigurationError {}

    /// Local dispersion value is not valid.
    public struct InvalidLocalStratumDispersion: NTPServerConfigurationError {}

    /// Polling interval is out of range - i.e. lower than 0 or higher than 127.
    public struct InvalidPollingInterval: NTPServerConfigurationError {}

    /// The configured NTP version is currently unsupported.
    public struct UnsupportedVersion: NTPServerConfigurationError {}

}
