import Configuration
import NTP

/// NTP Server Configuration
///
public struct NTPServerConfiguration: Sendable {

    /// Network interface to listen to queries
    public var host: String

    /// UDP port to listen to queries
    public var port: Int

    /// Supported protocol versions
    public var supportedVersion: Int

    /// NTPv5: Supported timescales
    public var supportedTimescale: NTPv5Timescale

    /// Reported polling interval for clients
    public var pollingInterval: Int

    // TODO: Add more options:
    // * NTS Configuration?
    // * MAC Extension

    ///
    /// - Parameters:
    ///    - config: A ``ConfigReader`` with a values set
    @available(macOS 15.0, *)
    public init(
        config: ConfigReader
    ) {
        self.host = config.string(forKey: "host", default: "[::]")
        self.port = config.int(forKey: "port", default: 123)
        self.supportedVersion = config.int(forKey: "supported_version", default: 5)
        self.supportedTimescale = NTPv5Timescale(
            timescale: config.string(forKey: "supported_timescale", default: "UTC")
        )
        self.pollingInterval = config.int(forKey: "polling_interval", default: 10)
    }

    ///
    /// - Parameters:
    ///    - host: Host to listen to, default to IPv6 loopback (`[::1]`)
    ///    - port: UDP port number, default to 123
    ///    - supportedVersion: By default only NTPv5
    ///    - supportedTimescales: For NTPv5, default to UTC
    public init(
        host: String = "[::]",
        port: Int = 123,
        supportedVersion: Int = 5,
        supportedTimescale: NTPv5Timescale = .UTC,
        pollingInterval: Int = 10
    ) {
        self.host = host
        self.port = port
        self.supportedVersion = supportedVersion
        self.supportedTimescale = supportedTimescale
        self.pollingInterval = pollingInterval
    }
}
