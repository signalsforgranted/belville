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
import NTP
import NTPClient
import NTPServer
import NTSServer
import ServiceLifecycle
import Sync
import SystemPackage

// Required for exit()
#if os(macOS)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#else
#error("Unsupported platform!")
#endif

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

struct ClientSyncSource: UpstreamSyncSource {
    let currentSnapshot: @Sendable () async -> TimeSnapshot
    var rootDelay: NTPDuration {
        get async { await currentSnapshot().rootDelay }
    }

    var leapIndicator: LeapIndicator {
        get async { await currentSnapshot().leapIndicator }
    }

    func rootDispersion(at time: Timestamp64) async -> NTPDuration {
        await currentSnapshot().rootDispersion(at: time)
    }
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
        var services: [any Service] = []
        var upstreamSource: (any UpstreamSyncSource)?

        // NTP Server
        if let clientConfig = try? NTPClientConfiguration(config: configReader) {
            do {
                let ntpClient = try NTPClient(logger: logger, config: clientConfig)
                // TODO: allow config to disable this, even if it feels backwards
                let synchronisation = try await ntpClient.synchroniser(setClock: true)
                services.append(synchronisation.service)
                upstreamSource = ClientSyncSource(currentSnapshot: synchronisation.currentSnapshot)
            } catch {
                logger.critical("Unable to initialise upstream synchronisation: \(error)")
                exit(1)
            }
        } else {
            logger.warning("No upstream configuration found, local clock will not be synchronised!")
        }
        let ntpServer = NTPServer(config: config, logger: logger, upstreamSource: upstreamSource)
        services.append(ntpServer)

        // NTS Server
        if configReader.string(forKey: "ntske.cert_file") != nil {
            do {
                let ntsServerConfig = try NTSServerConfiguration(config: configReader)
                services.append(NTSServer(config: ntsServerConfig, logger: logger))
            } catch {
                logger.critical("Invalid NTS-KE configuration - \(error)")
                exit(1)
            }
        } else {
            logger.warning("No NTS-KE configuration found, NTS-KE server will not start!")
        }

        let serviceGroup = ServiceGroup(
            services: services,
            gracefulShutdownSignals: [.sigterm],
            logger: logger
        )
        try await serviceGroup.run()
    }
}
