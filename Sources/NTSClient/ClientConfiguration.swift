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
import NIOSSL
import NTS

public struct NTSClientConfiguration: Sendable {

    /// Host name or IP to connect to
    public let host: String

    /// Port to connect to
    public let port: Int

    /// TLS configuration to use when connecting to the NTS-KE server
    let tlsConfig: TLSConfiguration

    /// AEAD (Authenticated Encryption with Associated Data) algorithms requested
    let offeredAlgorithms: [AEADNegotiationAlgorithm]

    /// NTP versions to offer in the NTS request
    let offeredProtocols: [NTSNPN]

    /// Duration to wait for a server's response before timing out and giving up
    public let queryTimeout: Duration

    /// - Parameters:
    ///   - host: The hostname or IP of the NTS-KE service
    ///   - port: TCP port (defaults to 4460)
    ///   - alpns: The ALPN(s) to request for the connection (defaults to "ntske/1")
    ///   - additionalTrustRoots: Add additional PEM formatted server/CA certificates to trust
    ///   - offeredAlgorithms: AEAD algorithm(s) to negotiate with servers
    ///   - offeredProtocols: NTP protocols to negotiate with servers
    ///   - queryTimeout: Duration to wait before timing out a server response
    public init(
        host: String,
        port: Int = 4460,
        alpns: [String] = ["ntske/1"],
        additionalTrustRoots: [NIOSSLCertificate] = [],
        offeredAlgorithms: [AEADNegotiationAlgorithm] = [.AEAD_AES_SIV_CMAC_256],
        offeredProtocols: [NTSNPN] = [.NTPv5Draft],
        queryTimeout: Duration = .seconds(5)
    ) {
        self.host = host
        self.port = port
        self.offeredAlgorithms = offeredAlgorithms
        self.offeredProtocols = offeredProtocols

        self.tlsConfig = Self.setupTLSConfiguration(alpns: alpns, additionalCerts: additionalTrustRoots)
        self.queryTimeout = queryTimeout
    }

    /// - Parameters:
    ///   - config: A `ConfigReader` with all required keys set
    /// - Throws: When required keys (currently only host) are not set.
    public init(config: ConfigReader) throws {
        self.host = try config.requiredString(forKey: "ntske_client.host")
        self.port = config.int(forKey: "ntske_client.port", default: 4460)
        let alpn = config.string(forKey: "ntske_client.alpn", default: "ntske/1")
        let caCerts = try config.stringArray(forKey: "ntske_client.ca_certs", default: [])
            .flatMap { try NIOSSLCertificate.fromPEMBytes(Array($0.utf8)) }
        self.tlsConfig = Self.setupTLSConfiguration(alpns: [alpn], additionalCerts: caCerts)

        // TODO: Make these accessible too, but require conversions
        self.offeredAlgorithms = [.AEAD_AES_SIV_CMAC_256]
        self.offeredProtocols = [.NTPv5Draft]

        self.queryTimeout = Duration.seconds(config.int(forKey: "ntske_client.query_timeout", default: 5))
    }

    private static func setupTLSConfiguration(alpns: [String], additionalCerts: [NIOSSLCertificate]) -> TLSConfiguration
    {
        var tlsConfig = TLSConfiguration.makeClientConfiguration()
        tlsConfig.minimumTLSVersion = .tlsv13
        tlsConfig.applicationProtocols = alpns
        tlsConfig.additionalTrustRoots = [.certificates(additionalCerts)]
        return tlsConfig
    }
}

///
public struct NTSEndpoint: Sendable, Decodable {

    /// Host of the NTS-KE service, or 'nil' when the same as the NTP server
    public let host: String?

    /// TCP port of the NTS-KE server
    public let port: Int

    /// PEM encoded certificates to additionally trust to the system trust chain
    ///
    /// This is intended for test scenarios or where it's acceptable to place certificates
    /// inside of configuration files.
    public let additionalTrustRoots: [String]

    /// List of PEM encoded file paths to additionally trust
    public let additionalTrustRootFiles: [String]

    private enum CodingKeys: String, CodingKey {
        case host, port, caCerts, caFiles
    }

    public init(
        host: String? = nil,
        port: Int = 4460,
        additionalTrustRoots: [String] = [],
        additionalTrustRootFiles: [String] = []
    ) {
        self.host = host
        self.port = port
        self.additionalTrustRoots = additionalTrustRoots
        self.additionalTrustRootFiles = additionalTrustRootFiles
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.host = try container.decodeIfPresent(String.self, forKey: .host)
        self.port = try container.decodeIfPresent(Int.self, forKey: .port) ?? 4460
        self.additionalTrustRoots = try container.decodeIfPresent([String].self, forKey: .caCerts) ?? []
        self.additionalTrustRootFiles = try container.decodeIfPresent([String].self, forKey: .caFiles) ?? []
    }
}
