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
import NTSClient
import Sync
import Yams

/// Represents an individual server to synchronise to.
public struct NTPServerEndpoint: Sendable, Decodable {

    /// Hostname
    ///
    /// This can be either a literal IP address or hostname.
    public let host: String

    /// Port number of server
    ///
    /// By default, NTP's allocated port is assumed.
    public let port: Int

    /// Starting polling interval.
    ///
    /// Servers may return with a value to inform the client to adjust its interval.
    /// The default is 64 seconds, as this is the recommendation for internet based NTP.
    public let pollInterval: Int

    /// NTS-KE server information
    public let nts: NTSEndpoint?

    private enum CodingKeys: String, CodingKey {
        case host, port, pollInterval, nts
    }

    // TODO: Any other tuning parameters
    public init(host: String, port: Int = 123, pollInterval: Int = 64, nts: NTSEndpoint? = nil) {
        self.host = host
        self.port = port
        self.pollInterval = pollInterval
        self.nts = nts
    }

    /// Interface for initialisation when reading from YAML configuration
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.host = try container.decode(String.self, forKey: .host)
        self.port = try container.decode(Int.self, forKey: .port)
        self.pollInterval = try container.decodeIfPresent(Int.self, forKey: .pollInterval) ?? 64
        self.nts = try container.decodeIfPresent(NTSEndpoint.self, forKey: .nts)
    }
}

/// A pulse-per-second (PPS) source, for disciplining the sub-second section of the clock.
///
/// Pulses only say when the second occured, not which second, so any PPS source supplements NTP
/// servers rather than standing in for them completely.
public struct PPSEndpoint: Sendable {

    /// Path of the PPS device, e.g. "`/dev/pps0`".
    public let device: String

    /// Correction applied to each pulse's offset, either due to cable or receiver delay.
    var correction: NTPDuration = .zero

    /// Standard deviation in timestamping each pulse, in seconds.
    var jitter: Double = 1e-6

    /// Accuracy of the reference pulses, in seconds.
    var accuracy: Double = 1e-6

    /// Reported precision for this source, as seconds as
    var precision: Int8 = -23

    /// Largest root dispersion at which a pulse can identify the second.
    var armingThreshold: NTPDuration = .init(seconds: 0.05)

    /// How often the device is sampled.
    var fetchIntervalSeconds: Double = 0.5

    /// How long without a new pulse before the source is considered unusable.
    var pulseTimeoutSeconds: Double = 10

    /// Reference ID announced for this source
    var referenceId: UInt32 = ReferenceId.encode("PPS")!

    var fetchInterval: Duration { .seconds(fetchIntervalSeconds) }
    var pulseTimeout: Duration { .seconds(pulseTimeoutSeconds) }

    /// Filter takes a variance instead of a deviation, so the jitter is squared here.
    var measurementNoise: FixedMeasurementNoise {
        FixedMeasurementNoise(precision: jitter * jitter, accuracy: accuracy)
    }

    /// PPS polling configuration
    var sourceConfig: SourceConfig {
        var config = SourceConfig()
        config.pollIntervalLimits = PollIntervalLimits(min: PollInterval(exponent: 0), max: PollInterval(exponent: 4))
        config.initialPollInterval = PollInterval(exponent: 0)
        return config
    }

    /// The reference's own uncertainty, which enters the filter separately from the delay.
    var rootDispersion: NTPDuration { NTPDuration(seconds: accuracy) }

    public init(device: String) {
        self.device = device
    }

    public init?(config: ConfigReader) throws {
        guard let device = config.string(forKey: "device") else { return nil }
        self.device = device
        self.correction = NTPDuration(
            nanoseconds: Int64(config.int(forKey: "correction_nanoseconds", default: Int(correction.toNanoseconds())))
        )
        self.jitter = config.double(forKey: "jitter_seconds", default: jitter)
        self.accuracy = config.double(forKey: "accuracy_seconds", default: accuracy)
        self.precision = Int8(clamping: config.int(forKey: "precision_log2_seconds", default: Int(precision)))
        self.armingThreshold = NTPDuration(
            seconds: config.double(forKey: "arming_threshold_seconds", default: armingThreshold.toSeconds())
        )
        self.fetchIntervalSeconds = config.double(forKey: "fetch_interval_seconds", default: fetchIntervalSeconds)
        self.pulseTimeoutSeconds = config.double(forKey: "pulse_timeout_seconds", default: pulseTimeoutSeconds)
        if let code = config.string(forKey: "reference_id") {
            guard let referenceId = ReferenceId.encode(code) else {
                throw NTPClientConfigurationErrors.InvalidReferenceId()
            }
            self.referenceId = referenceId
        }
    }

    private static let `default`: PPSEndpoint = PPSEndpoint(device: "/dev/pps0")

}

/// General configuration options for the NTP Client.
public struct NTPClientOptions: Sendable {
    /// Supported NTP version
    public let supportedVersion: Int

    /// Upgrade an NTP connection from 4 → 5
    public let versionUpgrade: Bool

    /// Timescale to request
    public let timescale: NTPv5Timescale

    /// Maximum threads for the client to use
    public let maxThreads: Int

    /// Duration to wait for a server's response for timing out and giving up
    // TODO: Does this really belong here? It should go with the other polling limits/intervals
    public let queryTimeout: Duration

    public init(
        supportedVersion: Int = 4,
        versionUpgrade: Bool = true,
        timescale: NTPv5Timescale = .UTC,
        maxThreads: Int = 1,
        queryTimeout: Duration = .seconds(5)
    ) {
        self.supportedVersion = supportedVersion
        self.versionUpgrade = versionUpgrade
        self.timescale = timescale
        self.maxThreads = maxThreads
        self.queryTimeout = queryTimeout
    }
}

/// NTP Client Configuration
///
public struct NTPClientConfiguration: Sendable {

    /// List of servers to use as time source
    public var servers: [NTPServerEndpoint]

    /// Supported NTP version
    public let options: NTPClientOptions

    /// Local PPS source, if configured
    public let pps: PPSEndpoint?

    /// Configuration applied to sources
    public let sourceConfig: SourceConfig

    /// Kalman Filter specific configuration
    public let kalmanConfig: KalmanConfig

    /// High-level synchronisation configuration
    public let synchronisationConfig: SynchronisationConfig

    /// - Parameters:
    ///   - servers: List of NTP servers to synchronise from
    ///   - options: Configuration options for the client
    /// - Throws: if the server details fail validation
    public init(
        servers: [NTPServerEndpoint],
        options: NTPClientOptions,
        pps: PPSEndpoint? = nil,
        sourceConfig: SourceConfig = .default,
        kalmanConfig: KalmanConfig = .default,
        synchronisationConfig: SynchronisationConfig = .default
    ) throws {
        try Self.validate(servers)
        self.servers = servers
        self.options = options
        self.pps = pps
        self.sourceConfig = sourceConfig
        self.kalmanConfig = kalmanConfig
        self.synchronisationConfig = synchronisationConfig
    }

    /// - Parameters:
    ///   - config: A ConfigReader with all required keys set
    /// - Throws: when required configuration keys are not present
    public init(config: ConfigReader) throws {
        let serversYAML: String = try config.requiredString(forKey: "ntp_client.servers")
        let servers: [NTPServerEndpoint] = try YAMLDecoder().decode([NTPServerEndpoint].self, from: serversYAML)
        let supportedVersion = config.int(forKey: "ntp_client.supported_version", default: 4)
        guard [4, 5].contains(supportedVersion) else {
            throw NTPClientConfigurationErrors.UnsupportedVersion()
        }
        let versionUpgrade = config.bool(forKey: "ntp_client.version_upgrade", default: true)
        let timescale = try NTPv5Timescale(
            timescale: config.string(forKey: "ntp_client.timescale", default: "UTC")
        )
        if supportedVersion == 4, timescale != .UTC {
            throw NTPClientConfigurationErrors.UnsupportedTimescale()
        }

        let options = NTPClientOptions(
            supportedVersion: supportedVersion,
            versionUpgrade: versionUpgrade,
            timescale: timescale,
            maxThreads: config.int(forKey: "ntp_client.max_threads", default: 1)
        )
        try self.init(
            servers: servers,
            options: options,
            pps: try PPSEndpoint(config: config.scoped(to: "ntp_client.pps")),
            sourceConfig: try SourceConfig(config: config),
            kalmanConfig: KalmanConfig(config: config),
            synchronisationConfig: SynchronisationConfig(config: config)
        )
    }

    private static func validate(_ servers: [NTPServerEndpoint]) throws {
        guard !servers.isEmpty else { throw NTPClientConfigurationErrors.NoServersConfigured() }
        // TODO: other validations, host is mandatory
    }

}

public protocol NTPClientConfigurationError: Error {}

public enum NTPClientConfigurationErrors: Sendable {
    /// At least one server is required
    public struct NoServersConfigured: NTPClientConfigurationError {}

    /// When configuration contains a version of NTP we do not currently support
    public struct UnsupportedVersion: NTPClientConfigurationError {}

    /// When configuration attempts non-UTC timescale with NTP version 4
    public struct UnsupportedTimescale: NTPClientConfigurationError {}

    /// The specified reference ID is invalid
    public struct InvalidReferenceId: NTPClientConfigurationError {}
}
