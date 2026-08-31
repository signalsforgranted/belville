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
import Clock
import Configuration
import Logging
import NIOCore
import NIOPosix
import NIOSSL
import NTP
import NTPClient
import NTSClient
import ServiceLifecycle
import Sync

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

struct ArnoldArguments: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "arnold",
        abstract: "Query and synchronise time from an NTP or NTS server",
        usage: "arnold <ntp-host> [options]",
        discussion: """
            By default arnold won't set your local clock, performing only a single NTP query and
            printing the server's response. Pass --sync to poll continuously, and optionally
            --set-clock to discipline the local system clock, which requires CAP_SYS_TIME or root.

            To enable NTS protection, pass --use-nts. arnold will perform an NTS-KE handshake with
            the --nts-ke-host, or if not supplied the NTP host.

            Most arguments can be set with a corresponding environment variable, all prefixed with
            "ARNOLD_". Command line arguments will override environment variables.
            """
    )
    @Flag(
        help: ArgumentHelp(
            "Increase logging verbosity",
            discussion: "ARNOLD_VERBOSE - If either environment variable or argument are "
                + "set, verbosity will be increased."
        )
    )
    var verbose: Bool = false

    @Argument(
        help: ArgumentHelp(
            "NTP Server name to connect to",
            discussion: "Accepts a hostname or literal IPv4 or IPv6 address."
        )
    )
    var ntpHost: String

    @Option(
        help: ArgumentHelp(
            "UDP port to use for NTP",
            discussion: "ARNOLD_NTP_PORT - Defaults to 123."
        )
    )
    var ntpPort: Int?

    @Flag(
        help: ArgumentHelp(
            "Secure the request with NTS",
            discussion: "Perform an NTS-KE handshake before the NTP query and authenticate the exchange."
        )
    )
    var useNts: Bool = false

    @Option(help: ArgumentHelp("NTS-KE host to query", discussion: "ARNOLD_NTS_HOST - Defaults to the NTP host."))
    var ntsKeHost: String?

    @Option(help: ArgumentHelp("TCP port to use for NTS", discussion: "ARNOLD_NTS_PORT - Defaults to 4460."))
    var ntsKePort: Int?

    @Flag(
        help: ArgumentHelp(
            "Continuously synchronise instead of a single one-shot query",
            discussion: "ARNOLD_SYNC - Will run until interrupted."
        )
    )
    var sync: Bool = false

    @Flag(
        help: ArgumentHelp(
            "Update the system clock",
            discussion: "ARNOLD_SET_CLOCK - Requires sufficient privileges or will exit on failure."
        )
    )
    var setClock: Bool = false

    @Flag(
        help: ArgumentHelp(
            "Only perform an NTS-KE handshake without an NTP query",
            discussion: "Outputs the results from the NTS-KE handshake. Takes precedence over --sync."
        )
    )
    var onlyNts: Bool = false

    @Option(
        help: ArgumentHelp(
            "Additional certificate to trust alongside the system trust store",
            discussion: "Path to a PEM formatted certificate file, used for the NTS-KE handshake."
        )
    )
    var extraCert: String?
}

@main
struct Arnold {
    static func main() async throws {

        let options = ArnoldArguments.parseOrExit()
        let envConfig = ConfigReader(providers: [EnvironmentVariablesProvider()]).scoped(to: "arnold")

        // Set all the optional fields, the bare minimum is the host to query
        let (verbose, ntpPort, sync, setClock, ntsKeHost, ntsKePort) = (
            options.verbose || envConfig.bool(forKey: "verbose", default: false),
            options.ntpPort ?? envConfig.int(forKey: "ntp_port", default: 123),
            options.sync || envConfig.bool(forKey: "sync", default: false),
            options.setClock || envConfig.bool(forKey: "set_clock", default: false),
            options.ntsKeHost ?? envConfig.string(forKey: "nts_host", default: options.ntpHost),
            options.ntsKePort ?? envConfig.int(forKey: "nts_port", default: 4460)
        )

        var logger = Logger(label: "arnold")
        logger.logLevel = verbose ? .trace : .info
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 10)

        let ntsEndpoint: NTSEndpoint? =
            (options.useNts || options.onlyNts)
            ? NTSEndpoint(
                host: ntsKeHost,
                port: ntsKePort,
                additionalTrustRootFiles: options.extraCert.map { [$0] } ?? []
            )
            : nil

        let ntpClient = try NTPClient(
            logger: logger,
            config: NTPClientConfiguration(
                servers: [NTPServerEndpoint(host: options.ntpHost, port: ntpPort, nts: ntsEndpoint)],
                options: NTPClientOptions(),
                sourceConfig: try SourceConfig(config: envConfig),
                kalmanConfig: KalmanConfig(config: envConfig),
                synchronisationConfig: SynchronisationConfig(config: envConfig)
            )
        )

        do {
            if options.onlyNts {
                let ntsClient = try NTSClient(
                    config: NTSClientConfiguration(
                        host: ntsKeHost,
                        port: ntsKePort,
                        additionalTrustRoots: try options.extraCert.map { try NIOSSLCertificate.fromPEMFile($0) } ?? []
                    ),
                    logger: logger,
                    group: group
                )
                do {
                    let session: NTSSession = try await ntsClient.handshake()
                    logger.info(
                        """
                        NTS-KE handshake:
                        Protocol:   \(session.parameters.selectedProtocol)
                        Algorithm:  \(session.parameters.aeadAlgorithm)
                        NTP Server: \(session.parameters.ntpHost ?? session.ntsKeServerAddress.ipAddress ?? "unknown")
                        NTP Port:   \(session.parameters.ntpPort.map(Int.init) ?? ntpPort)
                        Cookies Received: \(session.parameters.cookies.count)
                        """
                    )

                } catch {
                    logger.error("NTS-KE failed - \(error)")
                }
                try await group.shutdownGracefully()

            } else if sync {  // Synchronise the clock via NTP
                let synchronisation = try await ntpClient.synchroniser(setClock: setClock)
                try await ServiceGroup(
                    services: [synchronisation.service],
                    gracefulShutdownSignals: [.sigterm],
                    logger: logger
                ).run()
            } else {  // Perform a "one-shot" NTP query
                var rng = RNG()
                let cookie = rng.next()

                logger.info(
                    "Sending one-shot request to \(String(describing: ntpClient.config.servers.first?.host)):\(String(describing: ntpClient.config.servers.first?.port))"
                )
                do {
                    let res = try await ntpClient.query(clientCookie: cookie)
                    let delta = res.rxTimestamp - res.txTimestamp
                    if !(cookie == res.data.clientCookie) {
                        logger.error("Response does not match request!")
                    }
                    let measurement = TwoWayMeasurement.compute(
                        origin: Timestamp64.fromTimeSpecToTimestamp64(res.txTimestamp),
                        receive: res.data.receiveTimestamp,
                        transmit: res.data.transmitTimestamp,
                        destination: Timestamp64.fromTimeSpecToTimestamp64((res.rxTimestamp)),
                        roundTripDelay: res.roundTripDelay,
                        rootDelay: res.data.rootDelay.toNTPDuration(),
                        rootDispersion: res.data.rootDispersion.toNTPDuration(),
                        leap: res.data.leapIndicator,
                        synchronised: res.data.flags.contains(.synchronized),
                        precision: res.data.precision
                    )

                    logger.info(  // TODO: Clean up time representations - 8601? Something else?
                        """
                        Response Received:
                        Stratum: \(res.data.stratum)
                        Timescale: \(res.data.timescale)
                        Next Poll: \(1 << res.data.poll) seconds
                        Transmit Time (T1):         \(res.txTimestamp)
                        Received Timestamp (T2):    \(res.data.receiveTimestamp)
                        Transmitted Timestamp (T3): \(res.data.transmitTimestamp)
                        Received Time (T4):         \(res.rxTimestamp)
                        Delay:  \(measurement.delay)
                        Offset: \(measurement.offset)
                        Duration: \(delta) ns
                        """
                    )
                } catch {
                    logger.error("Request failed")  // TODO: Print to STDERR
                    exit(1)
                }

            }
        } catch {
            logger.critical("Unable to start up - \(error)")
            exit(1)
        }
    }
}
