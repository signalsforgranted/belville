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

/// Each set of servers the client wishes to connect to
public struct NTPServerEndpoint: Sendable {

    /// Hostname - either DNS or IP address
    public let host: String

    /// Port number of server
    public let port: Int

    /// Starting polling interval.
    ///
    /// Servers may return with a value to inform the client to adjust its interval.
    /// The default is 64 seconds, as this is the recommendation for internet based NTP.
    public let pollInterval: Int = 64

    // TODO: NTS
}

/// NTP Client Configuration
///
public struct NTPClientConfiguration: Sendable {

    // TODO: Support multiple servers
    public var server: NTPServerEndpoint

    /// Supported NTP version
    public let supportedVersion: Int

    /// Timescale to request
    public let supportedTimescale: NTPv5Timescale

    /// Maximum threads for the client to use
    public let maxThreads: Int

    // TODO: NTS support

    /// - Parameters:
    ///     - config: A ConfigReader with all required keys set
    /// - Throws: when required configuration keys are not present
    public init(config: ConfigReader) throws {
        try self.server = NTPServerEndpoint(
            host: config.requiredString(forKey: "server"),
            port: config.requiredInt(forKey: "port")
        )
        self.supportedVersion = config.int(forKey: "supported_version", default: 5)
        self.supportedTimescale = NTPv5Timescale(
            timescale: config.string(forKey: "supported_timescale", default: "UTC")
        )
        self.maxThreads = config.int(forKey: "max_threads", default: 1)
    }

}
