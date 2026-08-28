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

import NIOCore
import NIOEmbedded
import NIOSSL
import Testing

@testable import NTS

/// We include this glue channel to keep unit testing free from propping up networking sockets and
/// keep everything in memory as much as possible. Unfortunately swift-nio has this available for
/// internal use, but does not make it public so we can't benefit.
final class BackToBackEmbeddedChannel {
    private(set) var client: EmbeddedChannel
    private(set) var server: EmbeddedChannel
    private let loop: EmbeddedEventLoop

    init() {
        self.loop = EmbeddedEventLoop()
        self.client = EmbeddedChannel(loop: self.loop)
        self.server = EmbeddedChannel(loop: self.loop)
    }
    func connectInMemory() throws {
        let addr = try SocketAddress(unixDomainSocketPath: "/tmp/key-exporter-tests")
        let connectFuture = self.client.connect(to: addr)
        self.server.pipeline.fireChannelActive()
        try self.interactInMemory()
        try connectFuture.wait()
    }

    func interactInMemory() throws {
        var workPresent = true
        while workPresent {
            workPresent = false
            self.loop.run()

            if let clientMsg = try self.client.readOutbound(as: IOData.self) {
                try self.server.writeInbound(clientMsg)
                workPresent = true
            }
            if let serverMsg = try self.server.readOutbound(as: IOData.self) {
                try self.client.writeInbound(serverMsg)
                workPresent = true
            }
        }
    }
}

struct NTSKeyExporterTests {

    let clientContext: ChannelHandlerContext

    let serverContext: ChannelHandlerContext

    init() throws {
        // This certificate and key pair were generated with the following:
        // ```
        // openssl req -x509 -newkey ed25519 -sha256 -days 3650 -nodes \
        //    -keyout private.pem -out cert.pem -subj '/CN=belville.example' \
        //    -extensions san \
        //    -config <(echo '[req]'; echo 'distinguished_name=req';
        //              echo '[san]'; echo 'subjectAltName=DNS:belville.example')
        // ```
        // This certificate will expire around March, 2036.
        let serverCertPem = """
            -----BEGIN CERTIFICATE-----
            MIIBNTCB6KADAgECAhQ/p0x527DbaYiGRWARUivQVav/7jAFBgMrZXAwGzEZMBcG
            A1UEAwwQYmVsdmlsbGUuZXhhbXBsZTAeFw0yNjAzMTIwOTE0MDNaFw0zNjAzMDkw
            OTE0MDNaMBsxGTAXBgNVBAMMEGJlbHZpbGxlLmV4YW1wbGUwKjAFBgMrZXADIQAg
            23ZzyIQEVdwC4NqSNEO7psOExse6A1XDmpTipTPXAaM+MDwwGwYDVR0RBBQwEoIQ
            YmVsdmlsbGUuZXhhbXBsZTAdBgNVHQ4EFgQUw6+Z69adIA+eHjpJ197YIYu3XyAw
            BQYDK2VwA0EAQelf9QRAJqknFEHOczPT+N0MbgLOjiWBTDAx9I2u5ze6D0LpbiOG
            UrWMJpHb75t51vAlwDqhKLSranwr1+rjDA==
            -----END CERTIFICATE-----
            """.utf8
        let serverKeyPem = """
            -----BEGIN PRIVATE KEY-----
            MC4CAQAwBQYDK2VwBCIEIFPM7PMMuPYgDfonIPZNIP29jSgnjo40XSehWUbO6Rng
            -----END PRIVATE KEY-----
            """.utf8

        let cert = try NIOSSLCertificate(bytes: Array(serverCertPem), format: .pem)
        let key = try NIOSSLPrivateKey(bytes: Array(serverKeyPem), format: .pem)

        var clientConfig = TLSConfiguration.makeClientConfiguration()
        clientConfig.certificateVerification = .noHostnameVerification
        clientConfig.trustRoots = .certificates([cert])
        clientConfig.minimumTLSVersion = .tlsv13
        clientConfig.verifySignatureAlgorithms = [.ed25519]
        var serverConfig = TLSConfiguration.makeServerConfiguration(
            certificateChain: [.certificate(cert)],
            privateKey: .privateKey(key)
        )
        serverConfig.minimumTLSVersion = .tlsv13
        let clientHandler = try NIOSSLClientHandler(
            context: try NIOSSLContext(configuration: clientConfig),
            serverHostname: "belville.example"
        )
        let serverHandler = NIOSSLServerHandler(context: try NIOSSLContext(configuration: serverConfig))

        let b2b = BackToBackEmbeddedChannel()
        try b2b.client.pipeline.syncOperations.addHandler(clientHandler)
        try b2b.server.pipeline.syncOperations.addHandler(serverHandler)
        try b2b.connectInMemory()

        self.clientContext = try b2b.client.pipeline.syncOperations.context(handler: clientHandler)
        self.serverContext = try b2b.server.pipeline.syncOperations.context(handler: serverHandler)
    }

    @Test("Exported keying material matches")
    func matchingExportedMaterial() throws {
        let client = try NTSNIOSSLKeyExporter(
            ntpVersion: .NTPv4,
            aeadAlgorithm: .AEAD_AES_SIV_CMAC_256,
            keyType: .serverToClient
        ).exportKey(context: self.clientContext)
        let server = try NTSNIOSSLKeyExporter(
            ntpVersion: .NTPv4,
            aeadAlgorithm: .AEAD_AES_SIV_CMAC_256,
            keyType: .serverToClient
        ).exportKey(context: self.serverContext)

        #expect(client == server)
        #expect(client.count == 32)
    }

    @Test("Client-to-server and server-to-client keys do not match")
    func clientAndServerKeysDontMatch() throws {
        let c2s = try NTSNIOSSLKeyExporter(
            ntpVersion: .NTPv4,
            aeadAlgorithm: .AEAD_AES_SIV_CMAC_256,
            keyType: .clientToServer
        ).exportKey(context: self.clientContext)
        let s2c = try NTSNIOSSLKeyExporter(
            ntpVersion: .NTPv4,
            aeadAlgorithm: .AEAD_AES_SIV_CMAC_256,
            keyType: .serverToClient
        ).exportKey(context: self.clientContext)
        #expect(c2s != s2c)
    }

}
