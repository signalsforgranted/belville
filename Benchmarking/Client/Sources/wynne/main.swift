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
// NIOPosix re-imports Glibc and friends, it gets the flag too.
@preconcurrency import NIOPosix
import NTP
import NTPClient
import NTSClient
import Sync

// Required for exit() and setvbuf(3)
#if os(macOS)
@preconcurrency import Darwin
#elseif canImport(Glibc)
@preconcurrency import Glibc
#elseif canImport(Musl)
@preconcurrency import Musl
#else
#error("Unsupported platform!")
#endif

struct WynneArguments: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "wynne",
        abstract: "Query time from an NTP or NTS server",
        usage: "wynne <ntp-host> [options]",
        discussion: """

            """
    )

    // Swift format really does make a bit of a mess with new lines and indentation here, sorry!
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
            discussion: "WYNNE_NTP_PORT - Defaults to 123."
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

    @Option(help: ArgumentHelp("NTS-KE host to query", discussion: "WYNNE_NTS_HOST - Defaults to the NTP host."))
    var ntsKeHost: String?

    @Option(help: ArgumentHelp("TCP port to use for NTS", discussion: "WYNNE_NTS_PORT - Defaults to 4460."))
    var ntsKePort: Int?

    @Option(
        help: ArgumentHelp(
            "Additional certificate to trust alongside the system trust store",
            discussion: "Path to a PEM formatted certificate file, used for the NTS-KE handshake."
        )
    )
    var extraCert: String?

    @Option(
        help: ArgumentHelp(
            "Number of requests to send",
            discussion:
                "WYNNE_COUNT - Each query will use a new client cookie."
        )
    )
    var count: Int = 1

    @Option(
        help: ArgumentHelp(
            "Milliseconds to wait between queries",
            discussion:
                "WYNNE_INTERVAL - Includes ±20% jitter so a fixed rate cannot alias with the periodic effects on the server."
        )
    )
    var interval: Int = 0

    func validate() throws {
        guard count >= 1 else { throw ValidationError("--count must be at least 1") }
    }
}

@main
struct Wynne {
    static func main() async throws {

        let options = WynneArguments.parseOrExit()
        let envConfig = ConfigReader(providers: [EnvironmentVariablesProvider()]).scoped(to: "wynne")

        // Set all the optional fields, the bare minimum is the host to query
        let (ntpPort, ntsKeHost, ntsKePort) = (
            options.ntpPort ?? envConfig.int(forKey: "ntp_port", default: 123),
            options.ntsKeHost ?? envConfig.string(forKey: "nts_host", default: options.ntpHost),
            options.ntsKePort ?? envConfig.int(forKey: "nts_port", default: 4460)
        )

        LoggingSystem.bootstrap(StreamLogHandler.standardError)
        var logger = Logger(label: "wynne")
        logger.logLevel = .info

        // Force line buffering to be enabled to prevent a crash or unexpected stop of the process
        // from taking some data with it on the way out.
        setvbuf(stdout, nil, _IOLBF, 0)

        let ntsEndpoint: NTSEndpoint? =
            options.useNts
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

            // At the moment Clock's `RNG()`` is package only, so let's use what it uses.
            var rng = SystemRandomNumberGenerator()
            var failures = 0

            // Headers should match the row print out below
            print("cookie,t1_ns,t2_ns,t3_ns,t4_ns,offset_ns,delay_ns,stratum,precision,leap,synchronised")

            for attempt in 0..<options.count {
                logger.debug(
                    "Sending request #\(attempt) to \(String(describing: ntpClient.config.servers.first?.host)):\(String(describing: ntpClient.config.servers.first?.port))"
                )

                do {
                    let cookie = rng.next()
                    let res = try await ntpClient.query(clientCookie: cookie)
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

                    // Print out results to STDOUT
                    let row = [
                        "\(cookie)",
                        "\(res.txTimestamp.nanoseconds)",
                        "\(res.data.receiveTimestamp.fromNTPUTCtoTimeSpec().nanoseconds)",
                        "\(res.data.transmitTimestamp.fromNTPUTCtoTimeSpec().nanoseconds)",
                        "\(res.rxTimestamp.nanoseconds)",
                        "\(measurement.offset.toNanoseconds())",
                        "\(measurement.delay.toNanoseconds())",
                        "\(res.data.stratum)",
                        "\(res.data.precision)",
                        "\(res.data.leapIndicator.rawValue)",
                        res.data.flags.contains(.synchronized) ? "1" : "0",
                    ]
                    print(row.joined(separator: ","))

                } catch {
                    failures += 1
                    logger.error("Request failed")
                }

                if options.interval > 0 && attempt < options.count - 1 {
                    let spread = options.interval / 5
                    let jitter = spread > 0 ? Int(rng.next() % UInt64(spread * 2 + 1)) - spread : 0
                    try await Task.sleep(for: .milliseconds(options.interval + jitter))
                }
            }

            if failures == options.count { exit(1) }

        } catch {
            logger.critical("Unable to start up - \(error)")
            exit(1)
        }
    }
}

// We extend here since it's only used here for printing out not elsewhere. The moment it has some
// other use, it can be placed elsewhere, keeping in mind it's extending _all_ uses of timespec.
extension Clock.TimeSpec {
    /// Nanoseconds since the Unix epoch.
    var nanoseconds: Int64 { Int64(tv_sec) * 1_000_000_000 + Int64(tv_nsec) }
}
