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

import Logging
import NIOCore
import NIOPosix
import NTP
import NTS
import NTSCrypto
import ServiceLifecycle

/// NTP Server
///
/// Handle the setup, teardown and running of networking for the server. For most use cases, this is
/// the user-friendly side of running a server with a given set of configuration.
public struct NTPServer: Service {

    /// Server configuration
    public let config: NTPServerConfiguration

    /// This server's reference ID
    private let referenceId: [UInt8]

    /// Logger
    private let logger: Logger

    /// Thread group for all tasks in the server
    private let group: MultiThreadedEventLoopGroup

    ///
    private let upstreamSource: (any UpstreamSyncSource)?

    // TODO: Is this necessary?
    public init(config: NTPServerConfiguration, logger: Logger, upstreamSource: (any UpstreamSyncSource)? = nil) {
        self.config = config
        self.logger = logger
        self.upstreamSource = upstreamSource
        self.group = MultiThreadedEventLoopGroup(numberOfThreads: config.maxThreads)

        // TODO: Support v4 and stratum 1 reference Identifiers (GPS, IP addresses, etc)
        self.referenceId = Self.generateReferenceId()

    }
}

extension NTPServer {

    /// Start the NTP service and serve requests
    ///
    /// - Throws: When bootstrap fails, for example configuration failure
    public func run() async throws {
        let config = self.config
        let logger = self.logger
        var bloomFilter = BloomFilter()
        try bloomFilter.add(self.referenceId)
        let processor = NTPServerProcessor(
            config: config,
            upstreamSource: self.upstreamSource,
            bloomFilter: bloomFilter
        )

        self.logger.info("Starting server on \(self.config.host):\(self.config.port)")
        if config.enabledVersions.contains(4), config.timescale != .UTC {
            logger.warning(
                "NTPv4 enabled with a \(config.timescale) timescale; NTPv4 only supports UTC so its requests will be dropped"
            )
        }

        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                for eventLoop in self.group.makeIterator() {
                    group.addTask {
                        let bootstrap = DatagramBootstrap(group: eventLoop)
                            // Enable SO_REUSEADDR and SO_REUSEPORT so that multiple handlers can
                            // listen in. This is not perfect, a client which consistently uses the
                            // same source port and IP will always (at least on Linux) hit the same
                            // handler.
                            .channelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
                            .channelOption(ChannelOptions.socketOption(.init(rawValue: SO_REUSEPORT)), value: 1)
                            .channelInitializer { channel in
                                channel.pipeline.addHandler(NTPServerHandler(logger: logger))
                            }
                        let asyncChannel:
                            NIOAsyncChannel<
                                AddressedEnvelope<NTPResultPacket>,
                                AddressedEnvelope<NTPResultPacket>
                            > = try await bootstrap.bind(host: config.host, port: config.port) { channel in
                                channel.eventLoop.makeCompletedFuture {
                                    try NIOAsyncChannel(wrappingChannelSynchronously: channel)
                                }
                            }
                        try await asyncChannel.executeThenClose { inbound, outbound in
                            for try await request in inbound.cancelOnGracefulShutdown() {
                                // TODO: Only activate if we're configured to serve NTS
                                // TODO: Can this process be optimised?
                                guard let opened = NTPServer.openNTSRequest(request.data, cookieKey: config.cookieKey)
                                else {
                                    logger.debug("Unauthenticated or invalid NTS request, dropping...")
                                    continue
                                }
                                guard let response = await processor.handleRequest(opened.packet.packet) else {
                                    logger.debug("Invalid request, ignoring...")
                                    continue
                                }

                                let sealedResponse: NTPPacket
                                do {
                                    sealedResponse = try NTPServer.sealNTSResponse(
                                        response,
                                        session: opened.session,
                                        cookieCount: opened.cookies,
                                        cookieKey: config.cookieKey
                                    )
                                } catch {
                                    logger.error("Failed to seal NTS response - \(error)")
                                    continue
                                }

                                try await outbound.write(
                                    AddressedEnvelope(
                                        remoteAddress: request.remoteAddress,
                                        data: NTPResultPacket(packet: sealedResponse, associatedData: nil)
                                    )
                                )
                            }

                        }
                    }
                }
                try await group.waitForAll()
            }
        } catch {
            try? await self.group.shutdownGracefully()
            throw error
        }
        try await self.group.shutdownGracefully()
    }

    /// Looks for an NTS Cookie, and if present decrypts and authenticates it.
    static func openNTSRequest(
        _ request: NTPResultPacket,
        cookieKey: NTSCookieKey?
    ) -> (packet: NTPResultPacket, session: NTSCookiePlaintext?, cookies: Int)? {
        guard let extensions = request.packet.extensions else { return (request, nil, 0) }
        var cookiePayload: [UInt8]?
        var placeholderCount = 0
        for ext in extensions {
            switch ext {
            case .ntsCookie(let bytes):
                cookiePayload = bytes
            case .ntsCookiePlaceholder:
                placeholderCount += 1
            default: continue
            }
        }
        guard let cookiePayload else { return (request, nil, 0) }
        guard let cookieKey, let session = try? NTSCookie.open(key: cookieKey, cookie: cookiePayload) else {
            return nil
        }
        let expected: NTSNPN =
            switch request.packet.version {
            case .v4: .NTPv4
            case .v5: .NTPv5Draft
            }
        guard session.nextProtocol == expected else { return nil }
        guard
            let decrypted = NTSExtensions.openAuthenticator(
                extensions: request.packet.extensions,
                associatedData: request.associatedData,
                key: session.clientToServerKey
            )
        else {
            return nil
        }
        let newPacket = NTPResultPacket(
            packet: request.packet,
            associatedData: request.associatedData,
            protectedExtensions: decrypted
        )
        return (newPacket, session, placeholderCount + 1)
    }

    /// Seals updated cookies and authentication into a response.
    /// If `session` is nil, we assume the request was not protected with NTS, so we fall through
    /// and return the response unmodified.
    static func sealNTSResponse(
        _ response: NTPPacket,
        session: NTSCookiePlaintext?,
        cookieCount: Int,
        cookieKey: NTSCookieKey?
    ) throws -> NTPPacket {
        guard let session, let cookieKey else { return response }
        let newCookies = try (0..<cookieCount).map { _ in
            NTPExtension.ntsCookie(try NTSCookie.seal(key: cookieKey, plaintext: session))
        }
        var buffer = ByteBufferAllocator().buffer(capacity: 1024)
        try NTPEncoder.writePacket(response, to: &buffer)
        let associatedData = buffer.readBytes(length: buffer.readableBytes) ?? []
        let authenticator = try NTSExtensions.sealAuthenticator(
            plaintextExtensions: newCookies,
            associatedData: associatedData,
            key: session.serverToClientKey
        )
        var sealed = response
        sealed.extensions = (sealed.extensions ?? []) + [authenticator]
        return sealed
    }

    /// For NTPv5 (as of draft -09) each server must generate a random 120-bit identifier as a
    /// reference ID, comprising of 10 12-bit values to fit within the Bloom filter.
    static func generateReferenceId() -> [UInt8] {
        (0..<15).map { _ in UInt8.random(in: .min ... .max) }
    }

}
