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

import Crypto
import NIOCore
import NTP

/// Encrypt and decrypt NTS related NTP extension fields.
///
/// This is where the AEAD encryption happens as the `NTP` target deliberately does not perform any
/// cryptographic functions. At present only `AES-SIV-CMAC-256` is supported, as it's required by
/// the protocol specification.
public struct NTSExtensions {

    /// Open (decrypt) the authenticator extension.
    ///
    /// - Parameters:
    ///   - packet: Parsed packet whose authenticator extension has been opened
    ///   - associatedData: The packet bytes up to the authenticator, which are authenticated but
    ///                     not encrypted
    ///   - key: The encryption key to use to decrypt
    /// - Returns: An array of NTP extensions from the payload, or `nil` on failure
    public static func openAuthenticator(
        in packet: NTPv5Packet,
        associatedData: [UInt8]?,
        key: [UInt8]
    ) -> [NTPExtension]? {
        guard let associatedData, let extensions = packet.extensions else { return nil }

        for ext in extensions {
            guard case .ntsAuthenticator(let nonce, let ciphertext) = ext else { continue }
            guard ciphertext.count >= AESSIVCMAC256.tagLength else { return nil }
            let tag = Array(ciphertext.prefix(AESSIVCMAC256.tagLength))

            guard
                let plaintext = try? AESSIVCMAC256.open(
                    key: SymmetricKey(data: key),
                    tag: tag,
                    ciphertext: Array(ciphertext.dropFirst(AESSIVCMAC256.tagLength)),
                    associatedData: [associatedData, nonce]
                )
            else { return nil }
            // Plain text inside should always be parsed as if it is NTPv4 padding, regardless of
            // the packet it came in (RFC 8915, Section 5.6)
            return try? NTPParser.parseProtectedExtensionFields(plaintext, ntpVersion: 4)
        }
        return nil
    }

    /// Seal (encrypt) the authenticator extension.
    ///
    /// - Parameters:
    ///   - plaintextExtensions: The payload of extensions to encrypt and sign
    ///   - associatedData: Packet bytes up to the authenticator to authenticate but not encrypt
    ///   - key: The symmetric key to encrypt with
    /// - Throws: When the AEAD seal operation fails
    /// - Returns: An `NTPExtension.ntsAuthenticator` extension with encrypted payload
    public static func sealAuthenticator(
        plaintextExtensions: [NTPExtension],
        associatedData: [UInt8],
        key: [UInt8]
    ) throws -> NTPExtension {
        var buffer = ByteBufferAllocator().buffer(capacity: 256)
        for ext in plaintextExtensions {
            // Plain text inside should always be parsed as if it is NTPv4 padding, regardless of
            // the packet it came in (RFC 8915, Section 5.6)
            try NTPExtension.to(ext, version: 4, to: &buffer)
        }
        let plaintext = buffer.readBytes(length: buffer.readableBytes) ?? []
        let nonce = unsafe SymmetricKey(size: .bits128).withUnsafeBytes { unsafe Array($0) }
        let (tag, ciphertext) = try AESSIVCMAC256.seal(
            key: SymmetricKey(data: key),
            plaintext: plaintext,
            associatedData: [associatedData, nonce]
        )
        return .ntsAuthenticator(nonce: nonce, ciphertext: tag + ciphertext)
    }
}
