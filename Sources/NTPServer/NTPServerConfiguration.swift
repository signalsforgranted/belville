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

    // TODO: Add more options:
    // * NTS Configuration?
    // * Supported NTP versions
    // * Supported Timescales
    // * MAC Extension

    ///
    /// - Parameters:
    ///     - interface: String to listen to queries, default to IPv6 loopback ([::1]
    ///     - port: UDP port number, default to 123
    public init(
        host: String = "[::1]",
        port: Int = 123
    ) {
        self.host = host
        self.port = port
    }
}
