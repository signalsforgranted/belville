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
import NTSCrypto
import Testing

@testable import NTS

struct NTSCookieTests {
    let key = NTSCookieKey(identifier: 1, key: SymmetricKey(size: .bits256))

    @Test("seal then open recovers the original plaintext")
    func roundTrip() throws {
        let plaintext = NTSCookiePlaintext(
            npn: .NTPv5Draft,
            algorithm: .AEAD_AES_SIV_CMAC_256,
            serverToClientKey: Array(repeating: 0xAA, count: 32),
            clientToServerKey: Array(repeating: 0xBB, count: 32)
        )
        let cookie = try NTSCookie.seal(key: key, plaintext: plaintext)
        let recovered = try NTSCookie.open(key: key, cookie: cookie)

        #expect(recovered.algorithm == plaintext.algorithm)
        #expect(recovered.serverToClientKey == plaintext.serverToClientKey)
        #expect(recovered.clientToServerKey == plaintext.clientToServerKey)
    }

    @Test("open throws UnknownKeyIdentifier when the identifier doesn't match")
    func mismatchedIdentifier() throws {
        let plaintext = NTSCookiePlaintext(
            npn: .NTPv5Draft,
            algorithm: .AEAD_AES_SIV_CMAC_256,
            serverToClientKey: Array(repeating: 0xAA, count: 32),
            clientToServerKey: Array(repeating: 0xBB, count: 32)
        )
        let cookie = try NTSCookie.seal(key: key, plaintext: plaintext)
        let wrongKey = NTSCookieKey(identifier: key.identifier &+ 1, key: key.key)

        #expect(throws: NTSCookieErrors.UnknownKeyIdentifier.self) {
            try NTSCookie.open(key: wrongKey, cookie: cookie)
        }
    }

    @Test("open surfaces the AEAD layer's authentication failure on a tampered cookie")
    func tamperedCookie() throws {
        let plaintext = NTSCookiePlaintext(
            npn: .NTPv5Draft,
            algorithm: .AEAD_AES_SIV_CMAC_256,
            serverToClientKey: Array(repeating: 0xAA, count: 32),
            clientToServerKey: Array(repeating: 0xBB, count: 32)
        )
        var cookie = try NTSCookie.seal(key: key, plaintext: plaintext)
        cookie[cookie.count - 1] ^= 0xFF

        #expect(throws: SIVErrors.AuthenticationFailure.self) {
            try NTSCookie.open(key: key, cookie: cookie)
        }
    }

    @Test("open throws when there is insufficient data")
    func truncatedCookie() throws {
        #expect(throws: NTSCookieErrors.MalformedCookie.self) {
            try NTSCookie.open(key: key, cookie: [0, 1, 2])
        }
    }

    @Test("NTSCookiePlaintext encodes and decodes without going through the AEAD layer")
    func plaintextRoundTrip() throws {
        let plaintext = NTSCookiePlaintext(
            npn: .NTPv5Draft,
            algorithm: .AEAD_AES_SIV_CMAC_256,
            serverToClientKey: Array(repeating: 0x11, count: 32),
            clientToServerKey: Array(repeating: 0x22, count: 32)
        )
        let decoded = try NTSCookiePlaintext(encoded: plaintext.encoded)
        #expect(decoded.algorithm == plaintext.algorithm)
        #expect(decoded.serverToClientKey == plaintext.serverToClientKey)
        #expect(decoded.clientToServerKey == plaintext.clientToServerKey)
    }

    @Test("NTSCookiePlaintext throws UnsupportedAlgorithm for AEAD_AES_SIV_CMAC_384")
    func unsupportedAlgorithm() throws {
        var encoded: [UInt8] = [0x00, 0x00, 0x00, 0x10]  // AEAD_AES_SIV_CMAC_384
        encoded += Array(repeating: 0, count: 96)
        #expect(throws: NTSCookieErrors.UnsupportedAlgorithm.self) {
            try NTSCookiePlaintext(encoded: encoded)
        }
    }

    @Test("Sealed cookies are a multiple of four bytes in length")
    func cookieLengthIsFourByteAligned() throws {
        let plaintext = NTSCookiePlaintext(
            npn: .NTPv5Draft,
            algorithm: .AEAD_AES_SIV_CMAC_256,
            serverToClientKey: Array(repeating: 0x11, count: 32),
            clientToServerKey: Array(repeating: 0x22, count: 32)
        )
        let cookie = try NTSCookie.seal(key: key, plaintext: plaintext)
        #expect(cookie.count == 104)
        #expect(cookie.count % 4 == 0)
    }
}
