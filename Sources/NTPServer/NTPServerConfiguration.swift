import NTP

/// NTP Server Configuration
///
/// - Note: This does not yet use
///     [swift-configuration](https://github.com/apple/swift-configuration), because as of
///     1.0.0-alpha.1 appears only available for specific versions of macOS.
public struct NTPServerConfiguration: Sendable {

    /// Network interface to listen to queries
    public var host: String

    /// UDP port to listen to queries
    public var port: Int

    /// Supported protocol versions
    public var supportedVersions: [Int]

    /// NTPv5: Supported timescales
    public var supportedTimescales: [NTPv5Timescale]

    // TODO: Add more options:
    // * NTS Configuration?
    // * MAC Extension

    ///
    /// - Parameters:
    ///    - host: Host to listen to, default to IPv6 loopback (`[::1]`)
    ///    - port: UDP port number, default to 123
    ///    - supportedVersions: By default only NTPv5
    ///    - supportedTimescales: For NTPv5, default to UTC
    public init(
        host: String = "[::1]",
        port: Int = 123,
        supportedVersions: [Int] = [5],
        supportedTimescales: [NTPv5Timescale] = [.UTC]
    ) {
        self.host = host
        self.port = port
        self.supportedVersions = supportedVersions
        self.supportedTimescales = supportedTimescales
    }
}
