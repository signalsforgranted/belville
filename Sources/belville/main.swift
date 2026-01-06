import ArgumentParser
import Configuration
import Logging
import NTPServer
import SystemPackage

@available(macOS 15.0, *)
struct BelvilleArguments: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "belville is an NTP server",
        usage: "belville <configuration file>",
        discussion: """
            --verbose should be avoided in production deployments.
            """
    )

    @Flag(help: ArgumentHelp("Increase logging verbosity"))
    var verbose: Bool = false

    @Argument(
        help: ArgumentHelp("Path to JSON configuration file"),
        completion: .file(extensions: ["json"]),
        transform: { str in FilePath(str) }
    )
    var configFile: FilePath
}

if #available(macOS 15.0, *) {
    let options = BelvilleArguments.parseOrExit()
    var logger = Logger(label: "belville")
    logger.logLevel = options.verbose ? .trace : .info
    let configReader = ConfigReader(
        providers: [
            EnvironmentVariablesProvider(),
            try await FileProvider<JSONSnapshot>(filePath: options.configFile, allowMissing: true),
        ]
    )
    let config = try NTPServerConfiguration(config: configReader)
    let server = NTPServer(config: config, logger: logger)
    try server.start()
}
