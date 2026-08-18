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
import Clock
import Configuration
import Logging
import NIOSSL
import NTPClient
import NTSClient
import ServiceLifecycle
import Sync

struct ArnoldArguments: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "arnold is an NTP and NTS client",
        usage: "arnold <host> [port]",
        discussion: """
            By default arnold won't set your local clock, only returning the response from server.
            """
    )
    @Flag(help: ArgumentHelp("Increase logging verbosity"))
    var verbose: Bool = false

    @Argument(help: ArgumentHelp("Server name to connect to"))
    var host: String

    @Argument(help: ArgumentHelp("UDP port to use"))
    var port: Int?

    @Flag(help: ArgumentHelp("Continuously synchronise instead of a single one-shot query"))
    var sync: Bool = false

    @Flag(help: ArgumentHelp("Update the system clock - requires privileges"))
    var setClock: Bool = false

    @Flag(help: ArgumentHelp("Only perform an NTS-KE handshake without an NTP query"))
    var onlyNts: Bool = false

    @Option(help: ArgumentHelp("PEM formatted certificate to trust in addition to the system trust store"))
    var extraCert: String?
}

let options = ArnoldArguments.parseOrExit()
let envConfig = ConfigReader(providers: [EnvironmentVariablesProvider()]).scoped(to: "arnold")

// Set all the optional fields, the bare minimum is the host to query
let (verbose, port, sync, setClock) = (
    options.verbose || envConfig.bool(forKey: "verbose", default: false),
    options.port ?? envConfig.int(forKey: "port", default: 123),
    options.sync || envConfig.bool(forKey: "sync", default: false),
    options.setClock || envConfig.bool(forKey: "setClock", default: false)
)

var logger = Logger(label: "arnold")
logger.logLevel = verbose ? .trace : .info

let ntpClient = try NTPClient(
    logger: logger,
    config: NTPClientConfiguration(
        servers: [NTPServerEndpoint(host: options.host, port: port)],
        options: NTPClientOptions()
    )
)

if options.onlyNts {  // Only perform an NTS-KE handshake
    let ntsClient = try NTSClient(
        config: NTSClientConfiguration(
            host: options.host,
            port: options.port ?? 4460,
            additionalTrustRoots: try options.extraCert.map { try NIOSSLCertificate.fromPEMFile($0) } ?? []
        ),
        logger: logger
    )
    do {
        let session: NTSSession = try await ntsClient.handshake()
        logger.info(
            """
            NTS-KE handshake:
            Protocol:   \(session.parameters.selectedProtocol)
            Algorithm:  \(session.parameters.aeadAlgorithm)
            NTP Server: \(session.parameters.ntpHost ?? session.ntsKeServerAddress.ipAddress ?? "unknown")
            NTP Port:   \(session.parameters.ntpPort ?? 123)
            Cookies Received: \(session.parameters.cookies.count)
            """
        )
    } catch {
        logger.error("NTS-KE handshake failed - \(error)")
    }
    try await ntsClient.group.shutdownGracefully()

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
        logger.info(  // TODO: Clean up time representations - 8601? Something else?
            """
            Response Received:
            Stratum: \(res.data.stratum)
            Timescale: \(res.data.timescale)
            Next Poll: \(res.data.poll) seconds
            Transmit Time (T1):         \(res.txTimestamp)
            Received Timestamp (T2):    \(res.data.receiveTimestamp)
            Transmitted Timestamp (T3): \(res.data.transmitTimestamp)
            Received Time (T4):         \(res.rxTimestamp)
            Duration: \(delta) ns
            """
        )
    } catch {
        logger.error("Request failed")  // TODO: Print to STDERR
    }

}
