import Configuration
import NTP

/// Each set of servers the client wishes to connect to
///
///
public struct NTPClientEndpoint: Sendable {
    public let ntpServerHost: String
    
    public let ntpServerPort: Int
    
    // TODO: NTS
}

/// NTP Client Configuration
///
public struct NTPClientConfiguration: Sendable {

    public var servers: [NTPClientEndpoint]?
    
    public let supportedVersion: Int
    
    public let supportedTimescale: NTPv5Timescale
    
    public let maxThreads: Int
    // TODO: NTS support
    
    @available(macOS 15.0, *)
    public init(config: ConfigReader) {
        // TODO: Iterate in configuration
        self.supportedVersion = config.int(forKey: "supported_version", default: 5)
        self.supportedTimescale = NTPv5Timescale(
            timescale: config.string(forKey: "supported_timescale", default: "UTC")
        )
        self.maxThreads = config.int(forKey: "max_threads", default: 1)
    }

}
