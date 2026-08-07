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
import NTPClient
import ServiceLifecycle
import Sync

struct ArnoldArguments: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "arnold is an NTP client",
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
}

let options = ArnoldArguments.parseOrExit()
let envConfig = ConfigReader(providers: [EnvironmentVariablesProvider()]).scoped(to: "arnold")

let (verbose, port, sync, setClock) = (
    options.verbose || envConfig.bool(forKey: "verbose", default: false),
    options.port ?? envConfig.int(forKey: "port", default: 123),
    options.sync || envConfig.bool(forKey: "sync", default: false),
    options.setClock || envConfig.bool(forKey: "setClock", default: false)
)

var logger = Logger(label: "arnold")
logger.logLevel = verbose ? .trace : .info

let client = try NTPClient(
    logger: logger,
    config: NTPClientConfiguration(
        servers: [NTPServerEndpoint(host: options.host, port: port)],
        options: NTPClientOptions()
    )
)

if sync {
    let synchronisation = try await client.synchroniser(setClock: setClock)
    try await ServiceGroup(
        services: [synchronisation.service],
        gracefulShutdownSignals: [.sigterm],
        logger: logger
    ).run()
} else {
    var rng = RNG()
    let cookie = rng.next()

    logger.info(
        "Sending one-shot request to \(String(describing: client.config.servers.first?.host)):\(String(describing: client.config.servers.first?.port))"
    )
    do {
        let res = try await client.query(clientCookie: cookie)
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
