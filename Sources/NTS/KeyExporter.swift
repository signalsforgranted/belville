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
import NIOSSL

/// Provider which can access the exported keying material in the TLS connection.
public struct NTSNIOSSLKeyExporter {

    /// TLS Exporter label, this should match the IANA TLS Exporter Labels registry:
    /// - SeeAlso:
    ///   - [IANA TLS Parameters Registry](https://www.iana.org/assignments/tls-parameters/tls-parameters.xhtml#exporter-labels)
    let label: String

    /// Key context
    ///
    /// Not be confused with the channel context.
    let keyContext: [UInt8]

    /// Length of bytes to request - aka the length of the key
    let keyLength: Int

    public init(label: String, keyContext: [UInt8], keyLength: Int) {
        self.label = label
        self.keyContext = keyContext
        self.keyLength = keyLength
    }

    public init(
        label: String = "EXPORTER-network-time-security",
        ntpVersion: NTSNPN,
        aeadAlgorithm: AEADNegotiationAlgorithm,
        keyType: KeyType
    ) {
        self.label = label
        // For NTS, RFC 8915 section 5.1 describes the key context value of three elements in 5 bytes:
        self.keyContext = [
            // Protocol Identifier
            UInt8(ntpVersion.rawValue >> 8),
            UInt8(ntpVersion.rawValue & 0xff),
            // AEAD Negotiated Algorithm
            UInt8(aeadAlgorithm.rawValue >> 8),
            UInt8(aeadAlgorithm.rawValue & 0xff),
            // Key Type
            keyType.rawValue,
        ]
        // Length of the key to request matches the byte size of the AEAD algorithm
        self.keyLength =
            switch aeadAlgorithm {
            case .AEAD_AES_SIV_CMAC_256: 32
            case .AEAD_AES_SIV_CMAC_384: 48
            case .AEAD_AES_SIV_CMAC_512: 64
            }
    }

    /// Export key from within a context handler.
    ///
    /// - Warning: This is not thread safe, and must be called in the connection's event loop.
    public func exportKey(context: ChannelHandlerContext) throws -> [UInt8] {
        let material = try context.pipeline.syncOperations.nioSSL_exportKeyingMaterial(
            label: self.label,
            context: self.keyContext,
            outputByteCount: self.keyLength
        )
        return Array(material)
    }

    /// Export keying material from a channel
    ///
    /// - Note: Unlike the synchronous context method, this is thread safe and may be called from off the event loop.
    public func exportKey(channel: any Channel) async throws -> [UInt8] {
        let material = try await channel.nioSSL_exportKeyingMaterial(
            label: self.label,
            context: self.keyContext,
            outputByteCount: self.keyLength
        ).get()
        return Array(material)
    }

}

/// The NTS key type
// FIXME: Does this need to live somewhere else?
public enum KeyType: UInt8 {
    case clientToServer = 0x00
    case serverToClient = 0x01
}
