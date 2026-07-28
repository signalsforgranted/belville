//============================================================================//
// This source file is part of the Belville project.
//
// Copyright 2025- the Belville authors.
// Licensed under Apache License v2.0.
//
// See LICENSE.txt for license information.
//
// SPDX-License-Identifier: Apache-2.0
//============================================================================//

import ArgumentParser
import Configuration
import Logging
import NTPServer
import ServiceLifecycle
import SystemPackage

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
        help: ArgumentHelp("Path to YAML configuration file"),
        completion: .file(extensions: ["yaml"]),
        transform: { str in FilePath(str) }
    )
    var configFile: FilePath
}

@main
struct Belville {

    static func main() async throws {
        var logger = Logger(label: "belville")
        let options = BelvilleArguments.parseOrExit()
        logger.logLevel = options.verbose ? .trace : .info
        let configReader = ConfigReader(
            providers: [
                EnvironmentVariablesProvider(),
                try await FileProvider<YAMLSnapshot>(filePath: options.configFile, allowMissing: true),
            ]
        )
        let config = try NTPServerConfiguration(config: configReader)
        let ntpServer = NTPServer(config: config, logger: logger)

        let serviceGroup = ServiceGroup(
            services: [ntpServer],
            gracefulShutdownSignals: [.sigterm],
            logger: logger
        )
        try await serviceGroup.run()

    }
}
