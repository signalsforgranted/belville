import Configuration
import NTP

/// Each set of servers the client wishes to connect to
///
///
public struct NTPServerEndpoint: Sendable {
    public let host: String

    public let port: Int

    // TODO: NTS
}

/// NTP Client Configuration
///
public struct NTPClientConfiguration: Sendable {

    // TODO: Support multiple servers
    public var server: NTPServerEndpoint

    public let supportedVersion: Int

    public let supportedTimescale: NTPv5Timescale

    public let maxThreads: Int
    // TODO: NTS support

    /// - Parameters:
    ///     - config: A ConfigReader with all required keys set
    /// - Throws: when required configuration keys are not present
    @available(macOS 15.0, *)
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
