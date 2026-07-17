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
import SystemPackage

struct ArnoldArguments: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "arnold is an NTP client",
        usage: "arnold <server> [port]",
        discussion: """
            By default arnold won't set your local clock, only return the response from server.
            """
    )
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
    logger.logLevel = options.verbose ? .trace : .info

    let configReader = ConfigReader(
        providers: [
            EnvironmentVariablesProvider(),
            InMemoryProvider(values: [
                "server": ConfigValue(stringLiteral: options.server),
                "port": ConfigValue(integerLiteral: options.port),
            ]),
        ]
    )

    var rng = RNG()
    let cookie = rng.next()
    let client = try NTPClient(logger: logger, config: NTPClientConfiguration(config: configReader))
    logger.info("Sending request to \(options.server):\(options.port)")
    do {
        let res = try await client.queryOnce(clientCookie: cookie)
        let delta = try Clock.timeDelta(start: res.txTimestamp, end: res.rxTimestamp)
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
