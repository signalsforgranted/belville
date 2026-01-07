import Configuration
import NTP

/// NTP Server Configuration
///
/// For certain types, the type which matches the use is preferred so that values
/// can be used without later conversion or coercion.
///
/// When using ``Configuration`` to set values, all camel case keys should directly
/// transpose to snake case, e.g. `someValue` is always `some_value`.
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
    /// For servers which are synchronised from a non-NTP source (like GPS), this
    /// should be set to 1. When using another NTP source it should be one number
    /// higher than the upstream, up to 15. Servers reporting a stratum 15 - 255
    /// can be configured, but clients should not synchronise with them.
    public let stratum: UInt8

    /// Reported polling interval for clients
    public let pollingInterval: Int8

    public let maxThreads: Int

    // TODO: Add more options:
    // * NTS Configuration?
    // * MAC Extension

    ///
    /// - Parameters:
    ///    - config: A ``ConfigReader`` with all required values set
    @available(macOS 15.0, *)
    public init(config: ConfigReader) throws {
        self.host = config.string(forKey: "host", default: "::")
        self.port = config.int(forKey: "port", default: 123)
        self.supportedVersion = config.int(forKey: "supported_version", default: 5)
        self.supportedTimescale = NTPv5Timescale(
            timescale: config.string(forKey: "supported_timescale", default: "UTC")
        )
        let stratum = config.int(forKey: "stratum", default: 1)
        if stratum > 255 || stratum < 0 {
            throw NTPServerConfigurationErrors.InvalidStratum()
        }  // TODO: Warn when value is > 15 && < 255
        self.stratum = UInt8(stratum)
        self.maxThreads = (config.int(forKey: "max_threads", default: 1))
        self.pollingInterval = Int8(config.int(forKey: "polling_interval", default: 64))
    }

    ///
    /// - Parameters:
    ///    - host: Host to listen to, default to all IPv6 addresses (`[::]`)
    ///    - port: UDP port number, default to 123
    ///    - supportedVersion: By default only NTPv5
    ///    - supportedTimescales: For NTPv5, default to UTC
    ///    - stratum: The announced stratum of the server, default is 1
    ///    - pollingInterval: The rate that clients should return, sent to them in responses
    public init(
        host: String = "::",
        port: Int = 123,
        supportedVersion: Int = 5,
        supportedTimescale: NTPv5Timescale = .UTC,
        stratum: UInt8 = 1,
        maxThreads: Int = 1,
        pollingInterval: Int8 = 10
    ) {
        self.host = host
        self.port = port
        self.supportedVersion = supportedVersion
        self.supportedTimescale = supportedTimescale
        self.stratum = stratum
        self.maxThreads = maxThreads
        self.pollingInterval = pollingInterval
    }
}

public protocol NTPServerConfigurationError: Error, Equatable {}

/// All errors when handling configuration
public enum NTPServerConfigurationErrors: Sendable {

    /// Stratum is out of range - i.e. a number less than 1 or higher than 255 was set.
    public struct InvalidStratum: NTPServerConfigurationError {}

}
