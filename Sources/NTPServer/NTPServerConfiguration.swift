/// NTP Server Configuration
///
/// - Note: This does not yet use
///     [swift-configuration](https://github.com/apple/swift-configuration), because as of
///     1.0.0-alpha.1 appears only available for specific versions of macOS.
public struct NTPServerConfiguration {

    /// Network interface to listen to queries
    public var interface: String

    /// UDP port to listen to queries
    public var port: Int

    // TODO: Add more options:
    // * NTS Configuration?
    // * Supported NTP versions
    // * Supported Timescales
    // * MAC Extension

    public init(
        interface: String = "[::1]",
        port: Int = 123
    ) {
        self.interface = interface
        self.port = port
    }
}
