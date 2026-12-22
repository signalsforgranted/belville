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

import AsyncDNSResolver
import Clock
import Logging
import NIOCore
import NIOPosix
import NIOSSL
import NTP
import NTS
import NTSClient
import ServiceLifecycle
import Sync

/// Responses from servers include the payload that came back, as well as computed values from
/// delay.
public struct NTPClientResponse {

    /// Time the packet was transmitted
    public let txTimestamp: Clock.TimeSpec

    /// Time the packet was received
    public let rxTimestamp: Clock.TimeSpec

    /// Total delay based on local monotonic source
    public let roundTripDelay: NTPDuration

    /// Returned NTP packet
    public let data: NTPPacket

    public init(
        txTimestamp: Clock.TimeSpec,
        rxTimestamp: Clock.TimeSpec,
        roundTripDelay: NTPDuration,
        data: NTPPacket
    ) {
        self.txTimestamp = txTimestamp
        self.rxTimestamp = rxTimestamp
        self.roundTripDelay = roundTripDelay
        self.data = data
    }
}

/// NTP Client
///
public struct NTPClient: Sendable {
    private let logger: Logger
    public let config: NTPClientConfiguration
    private let resolver: AsyncDNSResolver
    private let group: MultiThreadedEventLoopGroup

    /// - Parameters:
    ///   - logger: Logger to output debug messaging to
    ///   - config: An ``NTPClientConfiguration`` with servers and options
    /// - Throws: If the DNS resolver is unable to instantiate
    public init(logger: Logger, config: NTPClientConfiguration) throws {
        self.logger = logger
        self.config = config
        self.resolver = try AsyncDNSResolver()
        self.group = MultiThreadedEventLoopGroup(numberOfThreads: config.options.maxThreads)
    }
}

extension NTPClient {

    /// Perform a single NTP query
    ///
    /// - Parameter clientCookie: Random bytes included to match response with request
    /// - Throws: If resolving host fails or the connection fails, or when a server returns a KoD or
    ///           the NTPv5 equivalent
    /// - Returns: Time information returned by the server
    public func query(clientCookie: UInt64) async throws -> NTPClientResponse {
        guard config.servers.count == 1, let server = config.servers.first else {
            throw NTPClientErrors.onlyOneServerAllowed()
        }

        let nts = try await ntsSession(for: server)
        let addresses: [SocketAddress]
        if let nts {
            // If multiple IPs came back, we can't assume that all use the same shared keys,
            // so we use the peer we performed the handshake with rather than using the DNS answers.
            addresses = [
                try SocketAddress(
                    ipAddress: nts.session.parameters.ntpHost ?? nts.session.ntsKeServerAddress.ipAddress ?? "",
                    port: nts.session.parameters.ntpPort.map(Int.init) ?? server.port
                )
            ]
        } else {
            addresses = try await resolve(server)
        }
        guard !addresses.isEmpty else { throw NTPClientErrors.noHostsResolved() }

        // As we return v6 before v4, it's possible one may fail, so we try each in turn rather than
        // only using the first address in the response.
        var lastError: (any Error)?
        for address in addresses {
            let connection = NTPConnection(
                logger: self.logger,
                options: config.options,
                server: server,
                address: address,
                ntsSessionStore: nts?.store,
                group: self.group
            )
            do {
                let response = try await connection.query(
                    clientCookie: clientCookie,
                    version: config.options.supportedVersion,
                    upgrade: config.options.versionUpgrade
                )
                guard KissOfDeath.classify(response.data) == .none else {
                    self.logger.error("Server \(address) sent a Kiss-o'-Death, not using the response")
                    throw NTPClientErrors.kissOfDeath(packet: response.data)
                }
                return response
            } catch let error as NTPClientErrors.kissOfDeath {
                throw error
            } catch {
                self.logger.debug("Query to \(address) did not succeed, trying next host - \(error)")
                lastError = error
            }
        }
        throw lastError ?? NTPClientErrors.noHostsResolved()

    }

    /// Perform DNS queries on the given host name
    ///
    /// By default we do a AAAA and A record lookup (in that order), and return IPv6 addresses
    /// before IPv4.
    /// - Parameter server: The `NTPServerEndpoint` with host name set.
    /// - Returns: An array of `SocketAddress` on completion, which may be empty if DNS queries fail
    ///            or no hosts were found.
    /// - Throws: When there are DNS failures (but not timeout), or invalid addresses
    private func resolve(_ server: NTPServerEndpoint) async throws -> [SocketAddress] {
        // If we were already given an IP address, just return that
        if let literal = try? SocketAddress(ipAddress: server.host, port: server.port) {
            return [literal]
        }
        async let ipv6 = self.resolver.queryAAAA(name: server.host)
        async let ipv4 = self.resolver.queryA(name: server.host)
        let (aaaa, a) = try await (ipv6, ipv4)
        let addresses =
            try (aaaa.map { try SocketAddress(ipAddress: $0.address.description, port: server.port) })
            + (a.map { try SocketAddress(ipAddress: $0.address.description, port: server.port) })
        guard !addresses.isEmpty else { throw NTPClientErrors.noHostsResolved() }
        return addresses
    }

    /// Initialise an NTS session for a given NTP+NTS service, when configured.
    /// - Parameter server: Server to check for NTS configuration
    /// - Throws: If a configured certificate can't be read, or NTS-KE request fails
    /// - Returns: A seeded store and the session, or `nil` if no NTS configuration is present
    private func ntsSession(
        for server: NTPServerEndpoint
    ) async throws -> (store: NTSSessionStore, session: NTSSession)? {
        guard let nts = server.nts else { return nil }
        let trustRoots =
            try nts.additionalTrustRoots.flatMap {
                try NIOSSLCertificate.fromPEMBytes(Array($0.utf8))
            }
            + nts.additionalTrustRootFiles.flatMap {
                try NIOSSLCertificate.fromPEMFile($0)
            }
        let client = try NTSClient(
            config: NTSClientConfiguration(
                host: nts.host ?? server.host,
                port: nts.port,
                additionalTrustRoots: trustRoots,
                offeredProtocols: Self.ntsProtocols(self.config.options)
            ),
            logger: self.logger,
            group: self.group
        )
        let session = try await client.handshake()
        let store = NTSSessionStore(client: client)
        await store.refill(with: session)
        return (store, session)
    }

    /// NTS-KE protocols to offer, mirroring the version negotiation in plain NTP
    static func ntsProtocols(_ options: NTPClientOptions) -> [NTSNPN] {
        switch (options.supportedVersion, options.versionUpgrade) {
        case (4, true): [.NTPv5Draft, .NTPv4]
        case (4, false): [.NTPv4]
        default: [.NTPv5Draft]
        }
    }

    /// Bootstrap the clients to query and synchronise the clock.
    ///
    /// - Parameter setClock: If the underlying synchroniser can make clock adjustments to the system.
    /// - Throws: If any of the servers have DNS resolving issues
    /// - Returns: An `NTPSynchronisation` which can read (and potentially update) the system clock.
    public func synchroniser(setClock: Bool = false) async throws -> NTPSynchronisation {
        if setClock {
            return try await makeSynchroniser(disciplinedClock: SystemClock())
        } else {
            return try await makeSynchroniser(disciplinedClock: QueryOnlyClock(wrapped: SystemClock()))
        }
    }

    private func makeSynchroniser<C: NTPClock>(disciplinedClock: C) async throws -> NTPSynchronisation {
        var connections: [NTPConnection] = []
        for server in config.servers {
            do {
                if let nts = try await ntsSession(for: server) {
                    let address = try SocketAddress(
                        ipAddress: nts.session.parameters.ntpHost ?? nts.session.ntsKeServerAddress.ipAddress ?? "",
                        port: nts.session.parameters.ntpPort.map(Int.init) ?? server.port
                    )
                    connections.append(
                        NTPConnection(
                            logger: self.logger,
                            options: config.options,
                            server: server,
                            address: address,
                            ntsSessionStore: nts.store,
                            group: self.group
                        )
                    )
                } else {
                    let addresses = try await resolve(server)
                    connections += addresses.map {
                        NTPConnection(
                            logger: self.logger,
                            options: config.options,
                            server: server,
                            address: $0,
                            group: self.group
                        )
                    }
                }
            } catch {
                self.logger.warning("Skipping \(server.host): \(error)")
            }
        }

        guard !connections.isEmpty else {
            self.logger.error("\(config.servers.count) servers provided, but none could be resolved or used!")
            throw NTPClientErrors.noHostsResolved()
        }

        let controller = try KalmanClockController(
            clock: disciplinedClock,
            synchronisationConfig: config.synchronisationConfig,
            kalmanConfig: config.kalmanConfig,
            logger: self.logger
        )
        try await controller.takeControl()

        let currentSnapshot: @Sendable () async -> TimeSnapshot = {
            await controller.currentSnapshot()
        }

        var synchronisers: [any Service] = []
        var referenceIds: [ClockId: UInt32] = [:]
        for connection in connections {
            let synchroniser = NTPSynchroniser(
                connection: connection,
                controller: controller,
                options: config.options,
                clock: ContinuousClock(),
                logger: self.logger,
                sourceConfig: config.sourceConfig
            )
            referenceIds[synchroniser.sourceId] = ReferenceId.from(connection.address)
            synchronisers.append(synchroniser)
        }
        if let pps = config.pps, let synchroniser = ppsSynchroniser(pps, controller: controller) {
            referenceIds[synchroniser.sourceId] = pps.referenceId
            synchronisers.append(synchroniser)
        }
        let lookup = referenceIds

        return NTPSynchronisation(
            service: ServiceGroup(services: synchronisers, logger: self.logger),
            currentSnapshot: currentSnapshot,
            referenceId: { lookup[$0] }
        )
    }

    private func ppsSynchroniser<C: NTPClock>(
        _ endpoint: PPSEndpoint,
        controller: KalmanClockController<C>
    ) -> PPSSynchroniser<C, ContinuousClock>? {
        #if os(Linux)
        do {
            return
                PPSSynchroniser(
                    source: try PPSCharacterDevice(path: endpoint.device),
                    controller: controller,
                    endpoint: endpoint,
                    clock: ContinuousClock(),
                    logger: self.logger,
                    sourceConfig: endpoint.sourceConfig
                )
        } catch {
            self.logger.warning("Skipping PPS source \(endpoint.device): \(error)")
            return nil
        }
        #else
        self.logger.warning(
            "PPS source \(endpoint.device) configured, but PPS is only supported on Linux, this source won't be used"
        )
        return nil
        #endif
    }

}

public protocol NTPClientError: Error, Equatable {}

// TODO: Make casing of errors consistent across code-base
public enum NTPClientErrors: Sendable {

    /// More than one server was configured for a one-shot query
    public struct onlyOneServerAllowed: NTPClientError {}

    /// No hosts provided could be resolved
    public struct noHostsResolved: NTPClientError {}

    /// We're unable to get time from the local clock
    public struct unableToAcquireLocalClock: NTPClientError {}

    /// The client receives an insufficient amount of data in response
    public struct notEnoughBytes: NTPClientError {}

    /// Authentication of the packet with NTS fails
    public struct NTSVerificationFailed: NTPClientError {}

    /// Request timed out
    public struct queryTimeOut: NTPClientError {}

    /// The client cookie in response does not match the one sent in the request
    ///
    /// In NTPv5 this is sent in its specific field; in NTPv4 we use the origin timestamp.
    public struct clientCookieMismatch: NTPClientError {}

    /// Client received something that was not a response mode
    public struct unexpectedMode: NTPClientError {}

    /// Response from server is an NTP version doesn't match
    public struct versionMismatch: NTPClientError {}

    /// Every configured server has told the client to stop polling
    public struct allServersDenied: NTPClientError {}

    /// The server sent a Kiss-o'-Death, or its NTPv5 equivalent
    public struct kissOfDeath: NTPClientError {
        public let packet: NTPPacket
    }
}

public struct NTPSynchronisation: Sendable {
    public let service: any Service
    public let currentSnapshot: @Sendable () async -> TimeSnapshot

    /// The reference ID of a source, or `nil` if it has none
    public let referenceId: @Sendable (ClockId) async -> UInt32?
}

// Only to make testing easier and more accessible
public protocol NTPQuerier: Sendable {
    func query(clientCookie: UInt64, version: Int, upgrade: Bool) async throws -> NTPClientResponse
}

extension NTPConnection: NTPQuerier {}

/// Represents an NTP connection
///
/// We use the word "connection" loosely here as this is UDP where connections don't really exist.
public struct NTPConnection: Sendable {

    /// Logging instance to use
    private let logger: Logger

    /// NTP Client configuration options
    private let options: NTPClientOptions

    /// Server configuration details
    private let server: NTPServerEndpoint

    /// The specific IP address to connect to, as a DNS record contained in ``server`` may return multiple.
    let address: SocketAddress

    /// NTS Session state, `nil` when NTS is not in use for the connection
    private let ntsSessionStore: NTSSessionStore?

    private let group: MultiThreadedEventLoopGroup
    let processor: NTPClientProcessor

    public init(
        logger: Logger,
        options: NTPClientOptions,
        server: NTPServerEndpoint,
        address: SocketAddress,
        ntsSessionStore: NTSSessionStore? = nil,
        group: MultiThreadedEventLoopGroup
    ) {
        self.logger = logger
        self.options = options
        self.server = server
        self.address = address
        self.group = group
        self.processor = NTPClientProcessor(options)
        self.ntsSessionStore = ntsSessionStore
    }
}

extension NTPConnection {

    /// Perform a single query to the configured server(s)
    ///
    /// - Parameters:
    ///   - clientCookie: The client cookie. In NTPv4, this is sent as part as a timestamp.
    ///   - version: NTP version to send as
    ///   - upgrade: If the connection should upgrade version
    /// - Returns: An ``NTPClientResponse`` on receiving a successful response
    /// - Throws: if local clock can't be acquired, or there is an error writing
    public func query(clientCookie: UInt64, version: Int, upgrade: Bool) async throws -> NTPClientResponse {
        let material = try await self.ntsSessionStore?.material()
        // TODO: Timeout support
        let bootstrap = DatagramBootstrap(group: self.group)
            .channelInitializer { channel in
                channel.pipeline.addHandler(NTPClientHandler(logger: self.logger))
            }

        let channel: NIOAsyncChannel<NTPClientHandler.InboundOut, NTPClientHandler.OutboundIn> =
            try await bootstrap.connect(
                to: self.address
            ) { channel in
                channel.eventLoop.makeCompletedFuture {
                    try NIOAsyncChannel<NTPClientHandler.InboundOut, NTPClientHandler.OutboundIn>(
                        wrappingChannelSynchronously: channel
                    )
                }
            }
        return try await channel.executeThenClose { inbound, outbound in
            self.logger.debug("Sending time request to \(server.host):\(server.port)")
            let request: NTPPacket
            let uniqueIdentifier: [UInt8]?

            if let material {
                (request, uniqueIdentifier) = try self.processor.buildNTSRequest(
                    clientCookie: clientCookie,
                    material: material
                )
            } else if version == 4 {
                request = NTPClientProcessor.buildV4Request(
                    clientCookie: clientCookie,
                    upgrade: upgrade
                )
                uniqueIdentifier = nil
            } else {
                request = self.processor.buildV5Request(clientCookie: clientCookie)
                uniqueIdentifier = nil
            }

            var txTimestamp = Clock.TimeSpec()
            var txMonotonic = Clock.TimeSpec()
            guard Clock.sys_clock_gettime(Clock.realtime, &txTimestamp) == 0,
                Clock.sys_clock_gettime(Clock.monotonic, &txMonotonic) == 0
            else {
                self.logger.error("Unable to get local system time!")
                throw NTPClientErrors.unableToAcquireLocalClock()
            }

            try await outbound.write(
                AddressedEnvelope(
                    remoteAddress: self.address,
                    data: NTPResultPacket(packet: request, associatedData: nil)
                )
            )

            let (response, rxTimestamp, rxMonotonic) = try await self.awaitResponse(inbound)
            let packet: NTPPacket
            if let material, let uniqueIdentifier {
                guard
                    let opened = self.processor.openNTSResponse(
                        response.data,
                        material: material,
                        uniqueIdentifier: uniqueIdentifier
                    )
                else {
                    self.logger.warning("NTS response failed verification!")
                    throw NTPClientErrors.NTSVerificationFailed()
                }
                await self.ntsSessionStore?.store(cookies: opened.cookies)
                packet = opened.packet
            } else {
                packet = response.data.packet
            }

            guard packet.isResponse else {
                self.logger.warning("Response is not in server mode, discarding")
                throw NTPClientErrors.unexpectedMode()
            }

            switch (request.version, packet.version) {
            case (.v4, .v4(let fields)):
                guard fields.originTimestamp == Timestamp64(clientCookie) else {
                    self.logger.warning("Client cookie in an NTPv4 response does not match the request, discarding")
                    throw NTPClientErrors.clientCookieMismatch()
                }
            case (.v5, .v5(let fields)):
                guard fields.clientCookie == clientCookie else {
                    self.logger.warning("Client cookie in an NTPv5 response does not match the request, discarding")
                    throw NTPClientErrors.clientCookieMismatch()
                }
            default:
                self.logger.warning("Mismatch version from server")
                throw NTPClientErrors.versionMismatch()
            }

            return NTPClientResponse(
                txTimestamp: txTimestamp,
                rxTimestamp: rxTimestamp,
                roundTripDelay: NTPDuration(nanoseconds: Int64(rxMonotonic - txMonotonic)),
                data: packet
            )

        }
    }

    typealias TimedResponse = (
        response: AddressedEnvelope<NTPResultPacket>,
        rxTimestamp: Clock.TimeSpec,
        rxMonotonic: Clock.TimeSpec
    )

    func awaitResponse(
        _ inbound: NIOAsyncChannelInboundStream<AddressedEnvelope<NTPResultPacket>>
    ) async throws -> TimedResponse {
        try await withThrowingTaskGroup(of: TimedResponse.self) { group in
            group.addTask { try await self.readResponse(inbound) }
            group.addTask {
                try await Task.sleep(for: self.options.queryTimeout)
                throw NTPClientErrors.queryTimeOut()
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() else {
                throw NTPClientErrors.notEnoughBytes()
            }
            return result
        }
    }

    func readResponse(
        _ inbound: NIOAsyncChannelInboundStream<AddressedEnvelope<NTPResultPacket>>,
    ) async throws -> (
        response: AddressedEnvelope<NTPResultPacket>,
        rxTimestamp: Clock.TimeSpec,
        rxMonotonic: Clock.TimeSpec
    ) {
        var response: AddressedEnvelope<NTPResultPacket>?
        for try await message in inbound {
            response = message
            break
        }
        var rxTimestamp = Clock.TimeSpec()
        var rxMonotonic = Clock.TimeSpec()
        guard Clock.sys_clock_gettime(Clock.realtime, &rxTimestamp) == 0,
            Clock.sys_clock_gettime(Clock.monotonic, &rxMonotonic) == 0
        else {
            self.logger.error("Unable to get local system time!")
            throw NTPClientErrors.unableToAcquireLocalClock()
        }

        guard let response else {
            self.logger.error("Received insufficient data from the server!")
            throw NTPClientErrors.notEnoughBytes()
        }
        return (response, rxTimestamp, rxMonotonic)
    }
}
