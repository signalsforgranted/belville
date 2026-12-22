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

import Configuration
import Crypto
import NIOSSL
import NTS

public struct NTSServerConfiguration: Sendable {

    /// Network interface to listen to queries
    public let host: String

    /// TCP port
    public let port: Int

    /// The TLS ALPN (Application-Layer Protocol Negotiation) identifier
    ///
    /// - SeeAlso:
    //  [IANA TLS Extension Registry] (https://www.iana.org/assignments/tls-extensiontype-values/tls-extensiontype-values.xhtml#alpn-protocol-ids)
    private let alpn: String

    /// TLS Configuration comprising of the certification chain and private key
    let tlsConfig: TLSConfiguration

    /// The NTS cookie
    let cookieKey: NTSCookieKey

    /// Maximum threads to allocate
    public let maxThreads: Int = 1

    /// Next Protocols the server supports
    public let supportedProtocols: [NTSNPN]

    /// AEAD algorithms this server supports
    public let supportedAlgorithms: [AEADNegotiationAlgorithm]

    /// - Throws: If the TLS certificate configuration is not set or invalid
    public init(config: ConfigReader, cookieKey: NTSCookieKey, supportedProtocols: [NTSNPN] = [.NTPv5Draft]) throws {
        self.host = config.string(forKey: "ntske.host", default: "::")
        self.port = config.int(forKey: "ntske.port", default: 4460)
        self.alpn = config.string(forKey: "ntske.alpn", default: "ntske/1")

        self.supportedProtocols = supportedProtocols
        self.supportedAlgorithms = [.AEAD_AES_SIV_CMAC_256]

        let certChain = try config.requiredString(forKey: "ntske.cert_file")
        let priKey = try config.requiredString(forKey: "ntske.key_file")

        var tlsConfig = TLSConfiguration.makeServerConfiguration(
            certificateChain: try NIOSSLCertificate.fromPEMFile(certChain).map { .certificate($0) },
            privateKey: try .privateKey(.init(file: priKey, format: .pem))
        )

        // Set some basic parameters to comply with RFC 8915, RFC 7525, etc.
        tlsConfig.minimumTLSVersion = .tlsv13
        tlsConfig.applicationProtocols = [self.alpn]

        self.tlsConfig = tlsConfig

        // This value is currently not persistent, so a service which restarts will generate a new
        // key on start up and cause a mismatch with existing clients. Future support for persistent
        // cookies could be added in future if needed.
        self.cookieKey = cookieKey
    }

    /// Helper initialiser when TLS configuration needs to be changed from default
    ///
    /// This is useful for testing and non-standard setups.
    public init(
        config: ConfigReader,
        cookieKey: NTSCookieKey,
        tlsConfig: TLSConfiguration,
        supportedProtocols: [NTSNPN] = [.NTPv5Draft]
    ) {
        self.host = config.string(forKey: "ntske.host", default: "::")
        self.port = config.int(forKey: "ntske.port", default: 4460)
        self.alpn = config.string(forKey: "ntske.alpn", default: "ntske/1")
        self.tlsConfig = tlsConfig
        self.supportedProtocols = supportedProtocols
        self.supportedAlgorithms = [.AEAD_AES_SIV_CMAC_256]
        self.cookieKey = cookieKey
    }

}
