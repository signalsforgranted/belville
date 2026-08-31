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
import CryptoExtras

public enum AESSIVCMAC256 {
    /// Length of the key, represented as bytes not bits of combined K1 + K2
    public static let keyLength = 32

    ///
    public static let tagLength = 16

    public static func seal(
        key: SymmetricKey,
        plaintext: [UInt8],
        associatedData: [[UInt8]] = []
    ) throws -> (tag: [UInt8], ciphertext: [UInt8]) {
        try SIVEngine.seal(key: key, expectedKeyLength: keyLength, plaintext: plaintext, associatedData: associatedData)
    }

    public static func open(
        key: SymmetricKey,
        tag: [UInt8],
        ciphertext: [UInt8],
        associatedData: [[UInt8]] = []
    ) throws -> [UInt8] {
        try SIVEngine.open(
            key: key,
            expectedKeyLength: keyLength,
            tag: tag,
            ciphertext: ciphertext,
            associatedData: associatedData
        )
    }
}

/// Various functions for performing AES-SIV.
///
/// SIV (Synthetic Initialisation Vector) mode derives its IV from the plaintext and associated data
/// rather than taking one as input, so an accidentally repeated nonce leaks only that two messages
/// were identical. NTS requires it for exactly that reason.
///
/// - SeeAlso:
///     - [RFC 5297](https://www.rfc-editor.org/info/rfc5297/)
enum SIVEngine {

    /// Performs AES-SIV authenticated encryption
    ///
    /// - Parameters:
    ///   - key: The full SIV key; split in half to derive the S2V and CTR subkeys
    ///   - expectedKeyLength: Expected total key length in bytes
    ///   - plaintext: Data to encrypt.
    ///   - associatedData: Optional data to authenticate, not encrypt.
    /// - Throws: When key length does not match expected
    /// - Returns: The SIV and ciphertext
    public static func seal(
        key: SymmetricKey,
        expectedKeyLength: Int,
        plaintext: [UInt8],
        associatedData: [[UInt8]]
    ) throws -> (tag: [UInt8], ciphertext: [UInt8]) {
        let (k1, k2) = try splitKey(key, expectedKeyLength)
        let v = try S2V.compute(key: k1, components: associatedData + [plaintext])
        let q = maskedCounterBlock(from: v)
        let ciphertext = try AES._CTR.encrypt(plaintext, using: k2, nonce: AES._CTR.Nonce(nonceBytes: q))
        return (tag: v, ciphertext: Array(ciphertext))
    }

    /// Perform SIV authenticated decryption.
    ///
    /// - Parameters:
    ///   - key: The full SIV.
    ///   - expectedKeyLength: Expected total key length in bytes.
    ///   - tag: The SIV produced by `seal`.
    ///   - ciphertext: The text to decrypt.
    ///   - associatedData: The same components passed to `seal`
    /// - Throws: When key length does not match expected, or when tags do not correctly authenticate.
    /// - Returns: The verified plaintext.
    static func open(
        key: SymmetricKey,
        expectedKeyLength: Int,
        tag: [UInt8],
        ciphertext: [UInt8],
        associatedData: [[UInt8]]
    ) throws -> [UInt8] {
        let (k1, k2) = try splitKey(key, expectedKeyLength)
        let q = maskedCounterBlock(from: tag)
        let plaintext = try Array(AES._CTR.decrypt(ciphertext, using: k2, nonce: AES._CTR.Nonce(nonceBytes: q)))
        let expectedTag = try S2V.compute(key: k1, components: associatedData + [plaintext])
        guard constantTimeEquals(tag, expectedTag) else {
            throw SIVErrors.AuthenticationFailure()
        }
        return plaintext
    }

    /// Split key in its S2V (string-to-vector, used for authentication) and CTR (counter mode, used
    /// for encryption) subkeys
    ///
    /// - Parameters:
    ///   - key: The combined key
    ///   - expectedKeyLength: Expected length of key
    /// - Throws: If length does not match expected
    /// - Returns: The two separated keys
    private static func splitKey(_ key: SymmetricKey, _ expectedKeyLength: Int) throws -> (SymmetricKey, SymmetricKey) {
        guard key.bitCount == expectedKeyLength * 8 else {
            throw SIVErrors.InvalidKeySize()
        }
        let half = expectedKeyLength / 2
        return key.withUnsafeBytes { rawKey in
            (SymmetricKey(data: rawKey.prefix(half)), SymmetricKey(data: rawKey.suffix(half)))
        }
    }

    /// Clears the two bits CTR mode expects to remain zero.
    private static func maskedCounterBlock(from v: [UInt8]) -> [UInt8] {
        var q = v
        q[8] &= 0x7f
        q[12] &= 0x7f
        return q
    }

    /// Perform an equality check on two byte arrays
    ///
    /// - Parameters:
    ///   - a: First array
    ///   - b: Second array
    /// - Returns: False if the length or contents are not equal
    private static func constantTimeEquals(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for i in a.indices { diff |= a[i] ^ b[i] }
        return diff == 0
    }
}

public protocol SIVError: Error {}

public enum SIVErrors: SIVError {

    /// Key length does not match expected length
    public struct InvalidKeySize: SIVError {}

    /// A given authentication tag does not match expected
    public struct AuthenticationFailure: SIVError {}
}

enum S2V {

    /// Computes the S2V pseudo-random function; authenticates an ordered vector of
    /// distinct byte strings with a single 128-bit output.
    /// - Parameters:
    ///   - key: The S2V (CMAC) subkey - one half of a split SIV key.
    ///   - components:  The ordered vector of byte strings to authenticate
    /// - Throws: Whenever a throw in the underlying CMAC calls fail.
    /// - Returns: The 128-bit synthetic IV `V`.
    static func compute(key: SymmetricKey, components: [[UInt8]]) throws -> [UInt8] {
        precondition(!components.isEmpty, "S2V requires at least one component")

        var d = try cmac(key: key, message: [UInt8](repeating: 0, count: 16))
        for component in components.dropLast() {
            d = xor(dbl(d), try cmac(key: key, message: component))
        }
        let last = components[components.count - 1]
        let t = last.count >= 16 ? xorEnd(last, d) : xor(dbl(d), pad(last))
        return try cmac(key: key, message: t)
    }

    /// Doubles a 128-bit block in GF(2^128).
    ///
    /// This is the same operation AES-CMAC itself uses to derive its own subkeys; S2V uses it
    /// to combine multiple CMAC outputs.
    static func dbl(_ block: [UInt8]) -> [UInt8] {
        var result = [UInt8](repeating: 0, count: block.count)
        var carry: UInt8 = 0
        for i in stride(from: block.count - 1, through: 0, by: -1) {
            result[i] = (block[i] << 1) | carry
            carry = (block[i] & 0x80) >> 7
        }
        if block[0] & 0x80 != 0 {
            result[result.count - 1] ^= 0x87
        }
        return result
    }

    private static func cmac(key: SymmetricKey, message: [UInt8]) throws -> [UInt8] {
        var mac = try AES.CMAC(key: key)
        mac.update(data: message)
        return mac.finalize().withUnsafeBytes { Array($0) }
    }

    static func xor(_ a: [UInt8], _ b: [UInt8]) -> [UInt8] {
        var result = a
        for i in result.indices { result[i] ^= b[i] }
        return result
    }

    private static func xorEnd(_ a: [UInt8], _ b: [UInt8]) -> [UInt8] {
        var result = a
        let offset = result.count - b.count
        for i in b.indices { result[offset + i] ^= b[i] }
        return result
    }

    /// Pad a byte array to set length to 16 bytes total.
    static func pad(_ x: [UInt8]) -> [UInt8] {
        var result = x
        result.append(0x80)
        while result.count < 16 { result.append(0x00) }
        return result
    }
}
