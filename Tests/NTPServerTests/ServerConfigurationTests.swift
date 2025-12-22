import Configuration
import NTP
import Testing

@testable import NTPServer

@available(macOS 15.0, *)
func boilerPlateConfiguration() -> MutableInMemoryProvider {
    MutableInMemoryProvider(initialValues: [
        "host": "localhost",
        "port": 123,
        "stratum": 1,
        "supported_version": 5,
        "supported_timescale": "UTC",
    ])
}

@available(macOS 15.0, *)
@Test func invalidStratum() throws {
    #expect(throws: NTPServerConfigurationErrors.InvalidStratum.self) {
        let provider = boilerPlateConfiguration()
        provider.setValue(430, forKey: "stratum")
        let config = ConfigReader(provider: provider)
        let _ = try NTPServerConfiguration(config: config)
    }
}
