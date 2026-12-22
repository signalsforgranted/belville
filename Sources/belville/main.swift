//────────────────────────────────────────────────────────────────────────────────────────────────//
//  ┌────────────────┐
//  │   11  12  1    │  This source file is part of the Belville Project.
//  │  10    |    2  │  Copyright 2025- the Belville authors.
//  │  9     @ -- 3  │
//  │   8        4   │  Licensed under Apache License v2.0.
//  │    7  6  5     │
//  └────────────────┘
// SPDX-License-Identifier: Apache-2.0
//────────────────────────────────────────────────────────────────────────────────────────────────//

import ArgumentParser
import Configuration
import Logging
import NTP
import NTPClient
import NTPServer
import NTS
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
    let synchronisation: NTPSynchronisation

    func snapshot(at time: Timestamp64) async -> UpstreamSnapshot {
        let snapshot = await synchronisation.currentSnapshot()
        let referenceId: UInt32? =
            if let peer = snapshot.systemPeer { await synchronisation.referenceId(peer) } else { nil }
        return (
            rootDelay: snapshot.rootDelay,
            rootDispersion: snapshot.rootDispersion(at: time),
            leapIndicator: snapshot.leapIndicator,
            referenceTimestamp: snapshot.rootVarianceBaseTime,
            stratum: snapshot.stratum,
            referenceId: referenceId
        )
    }
}

@main
struct Belville {

    /// Exit status when every NTP server has denied us (EX_NOPERM in sysexits.h)
    static let allServersDeniedExitCode: Int32 = 77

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

        var services: [any Service] = []
        var upstreamSource: (any UpstreamSyncSource)?
        let cookieKey: NTSCookieKey? = configReader.string(forKey: "ntske.cert_file") != nil ? .generate() : nil

        // NTP server configuration, read early because NTS-KE offers only the versions it answers
        let ntpServerConfig: NTPServerConfiguration
        do {
            ntpServerConfig = try NTPServerConfiguration(config: configReader, cookieKey: cookieKey)
        } catch {
            logger.critical("Invalid NTP server configuration - \(error)")
            exit(1)
        }

        // NTS Server
        if let cookieKey {
            let ntsProtocols = NTPServerConfiguration.ntsProtocols(
                enabledVersions: ntpServerConfig.enabledVersions,
                timescale: ntpServerConfig.timescale
            )
            guard !ntsProtocols.isEmpty else {
                logger.critical("NTS-KE has no NTP version to offer: NTPv4 requires the UTC timescale")
                exit(1)
            }
            do {
                let ntsServerConfig = try NTSServerConfiguration(
                    config: configReader,
                    cookieKey: cookieKey,
                    supportedProtocols: ntsProtocols
                )
                services.append(NTSServer(config: ntsServerConfig, logger: logger))
            } catch {
                logger.critical("Invalid NTS-KE configuration - \(error)")
                exit(1)
            }
        } else {
            logger.warning("No NTS-KE configuration found, NTS-KE server will not start!")
        }

        // NTP Client
        //
        // This is setup before the server so that the values for upstream are set and usable,
        // or the server won't know and will run permanently in a unsynchronised state.
        if configReader.string(forKey: "ntp_client.servers") != nil {
            do {
                let ntpClientConfig = try NTPClientConfiguration(config: configReader)
                let ntpClient = try NTPClient(logger: logger, config: ntpClientConfig)
                // TODO: allow config to disable this, even if it feels backwards
                let synchronisation = try await ntpClient.synchroniser(setClock: true)
                services.append(synchronisation.service)
                upstreamSource = ClientSyncSource(synchronisation: synchronisation)
            } catch {
                logger.critical("Unable to initialise upstream synchronisation - \(error)")
                exit(1)
            }
        } else {
            logger.warning("No upstream configuration found, local clock will not be synchronised!")
        }

        // NTP Server
        services.append(NTPServer(config: ntpServerConfig, logger: logger, upstreamSource: upstreamSource))

        let serviceGroup = ServiceGroup(
            services: services,
            gracefulShutdownSignals: [.sigterm],
            logger: logger
        )
        do {
            try await serviceGroup.run()
        } catch is NTPClientErrors.allServersDenied {
            logger.critical("Every NTP server has told us to stop polling, shutting down")
            exit(Self.allServersDeniedExitCode)
        } catch {
            logger.critical("Service failure - \(error)")
            exit(1)
        }
    }
}
