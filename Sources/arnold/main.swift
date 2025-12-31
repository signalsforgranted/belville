import ArgumentParser
import Configuration
import Logging
import NTPClient
import SystemPackage

@available(macOS 15.0, *)
struct ArnoldArguments: ParsableCommand {
    @Flag(help: ArgumentHelp("Increase logging verbosity"))
    var verbose: Bool = false

    @Argument(help: ArgumentHelp("Server name to connect to"))
    var server: String

    @Argument(help: ArgumentHelp("UDP port to use"))
    var port: Int = 123
}

if #available(macOS 15.0, *) {
    let options = ArnoldArguments.parseOrExit()
    var logger = Logger(label: "arnold")
    logger.logLevel = options.verbose ? .trace : .warning

    let configReader = ConfigReader(
        providers: [
            EnvironmentVariablesProvider(),
            InMemoryProvider(values: [
                "server": ConfigValue(stringLiteral: options.server),
                "port": ConfigValue(integerLiteral: options.port),
            ]),
        ]
    )

    let client = try NTPClient(logger: logger, config: NTPClientConfiguration(config: configReader))
    print("Sending request to \(options.server):\(options.port)")
    do {
        let res = try await client.queryOnce()
        logger.info(
            """
            Response Received:
            Received Timestamp: \(res.data.receiveTimestamp)
            Transmitted Timestamp: \(res.data.transmitTimestamp)
            Duration: \(res.duration)ns
            """
        )
    } catch {
        logger.error("Request failed")  // TODO: Print to STDERR
    }
}
