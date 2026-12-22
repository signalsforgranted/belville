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
import NTSCrypto

// TODO: Documentation!

/// Represents the symmetric key and identifier
public struct NTSCookieKey: Sendable {
    public let identifier: UInt32
    public let key: SymmetricKey

    public init(identifier: UInt32, key: SymmetricKey) {
        self.identifier = identifier
        self.key = key
    }

    /// Generate a new symmetric cookie key
    /// - Parameter identifier: Identifies the key, defaults to zero
    public static func generate(identifier: UInt32 = 0) -> NTSCookieKey {
        NTSCookieKey(identifier: identifier, key: SymmetricKey(size: .bits256))
    }
}

/// Represents a plain text (not encrypted) form of an NTS cookie, including keys.
public struct NTSCookiePlaintext: Sendable {
    public let nextProtocol: NTSNPN
    public let algorithm: AEADNegotiationAlgorithm
    public let serverToClientKey: [UInt8]
    public let clientToServerKey: [UInt8]

    public init(
        npn: NTSNPN,
        algorithm: AEADNegotiationAlgorithm,
        serverToClientKey: [UInt8],
        clientToServerKey: [UInt8]
    ) {
        self.nextProtocol = npn
        self.algorithm = algorithm
        self.serverToClientKey = serverToClientKey
        self.clientToServerKey = clientToServerKey
    }
}

extension NTSCookiePlaintext {
    public var encoded: [UInt8] {
        let proto = nextProtocol.rawValue
        let alg = algorithm.rawValue
        // The protocol ID keeps the plaintext and sealed cookie divisible by four,
        // which prevents misalignment when encoded into an NTPv4 extension field.
        return [UInt8(proto >> 8), UInt8(proto & 0xff), UInt8(alg >> 8), UInt8(alg & 0xff)]
            + serverToClientKey
            + clientToServerKey
    }

    public init(encoded: [UInt8]) throws {
        guard encoded.count >= 4 else {
            throw NTSCookieErrors.InvalidPlaintext()
        }
        let rawValue = UInt16(encoded[2]) << 8 | UInt16(encoded[3])
        guard let nextProtocol = NTSNPN(rawValue: UInt16(encoded[0]) << 8 | UInt16(encoded[1])) else {
            throw NTSCookieErrors.UnsupportedProtocol()
        }
        guard let algorithm = AEADNegotiationAlgorithm(rawValue: rawValue) else {
            throw NTSCookieErrors.UnsupportedAlgorithm()
        }
        let keyLength: Int
        switch algorithm {
        case .AEAD_AES_SIV_CMAC_256:
            keyLength = 32
        default:
            throw NTSCookieErrors.UnsupportedAlgorithm()
        }
        guard encoded.count == 4 + keyLength * 2 else {
            throw NTSCookieErrors.InvalidPlaintext()
        }
        self.nextProtocol = nextProtocol
        self.algorithm = algorithm
        self.serverToClientKey = Array(encoded[4..<(4 + keyLength)])
        self.clientToServerKey = Array(encoded[(4 + keyLength)...])
    }
}

public protocol NTSCookieError: Error {}

public enum NTSCookieErrors: Sendable {
    /// Plaintext data is incorrect
    public struct InvalidPlaintext: NTSCookieError {}

    /// Unsupported NPN
    public struct UnsupportedProtocol: NTSCookieError {}

    /// Algorithm selected is not presently supported
    public struct UnsupportedAlgorithm: NTSCookieError {}

    /// Cookie provided is malformed
    public struct MalformedCookie: NTSCookieError {}

    /// Key Identifier does not match
    public struct UnknownKeyIdentifier: NTSCookieError {}
}

/// NTS Cookie
public enum NTSCookie {
    public static func seal(key: NTSCookieKey, plaintext: NTSCookiePlaintext) throws -> [UInt8] {
        let nonce = unsafe SymmetricKey(size: .bits128).withUnsafeBytes { unsafe Array($0) }
        let (tag, ciphertext) = try AESSIVCMAC256.seal(
            key: key.key,
            plaintext: plaintext.encoded,
            associatedData: [nonce]
        )
        var buffer = ByteBuffer()
        buffer.writeInteger(key.identifier, endianness: .big)
        buffer.writeBytes(nonce)
        buffer.writeBytes(tag)
        buffer.writeBytes(ciphertext)
        return buffer.readBytes(length: buffer.readableBytes) ?? []
    }

    public static func open(key: NTSCookieKey, cookie: [UInt8]) throws -> NTSCookiePlaintext {
        let nonceLength = 16
        let tagLength = 16

        var buffer = ByteBuffer(bytes: cookie)
        guard let identifier: UInt32 = buffer.readInteger(),
            let nonce = buffer.readBytes(length: nonceLength),
            let tag = buffer.readBytes(length: tagLength)
        else {
            throw NTSCookieErrors.MalformedCookie()
        }

        guard identifier == key.identifier else {
            throw NTSCookieErrors.UnknownKeyIdentifier()
        }
        let ciphertext = buffer.readBytes(length: buffer.readableBytes) ?? []

        let plaintext = try AESSIVCMAC256.open(key: key.key, tag: tag, ciphertext: ciphertext, associatedData: [nonce])
        return try NTSCookiePlaintext(encoded: plaintext)
    }
}
