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

import NIOCore
import NIOSSL

/// Provider which can access the exported keying material
public struct NTSNIOSSLKeyExporter {

    /// Channel context of the connection
    private let channelContext: ChannelHandlerContext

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

    public init(channelContext: ChannelHandlerContext, label: String, keyContext: [UInt8], keyLength: Int) {
        self.channelContext = channelContext
        self.label = label
        self.keyContext = keyContext
        self.keyLength = keyLength
    }

    public init(
        channelContext: ChannelHandlerContext,
        label: String = "EXPORTER-network-time-security",
        ntpVersion: NTSNPN,
        aeadAlgorithm: AEADNegotiationAlgorithm,
        keyType: KeyType
    ) {
        self.channelContext = channelContext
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

    public func exportKey() throws -> [UInt8] {
        let material = try self.channelContext.pipeline.syncOperations.nioSSL_exportKeyingMaterial(
            label: self.label,
            context: self.keyContext,
            outputByteCount: self.keyLength
        )
        return Array(material)
    }

}

/// The NTS key type
public enum KeyType: UInt8 {
    case clientToServer = 0x00
    case serverToClient = 0x01
}
