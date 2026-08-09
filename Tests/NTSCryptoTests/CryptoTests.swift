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

import Crypto
import Testing

@testable import NTSCrypto

struct NTSCryptoTests {

    // Small helper to convert values for test fixtures where the values have been extracted from RFCs,
    // so representation of the test vectors matches the document.
    func hex(_ s: String) -> [UInt8] {
        let clean = s.filter { !$0.isWhitespace }
        return stride(from: 0, to: clean.count, by: 2).map {
            let start = clean.index(clean.startIndex, offsetBy: $0)
            let end = clean.index(start, offsetBy: 2)
            return UInt8(clean[start..<end], radix: 16)!
        }
    }

    @Test("Double block matches vectors in RFC 5297 Appexdix A.1")
    func doubleMatchesSpecificationVector() {
        let cmacZero = hex("0e04dfaf c1efbf04 01405828 59bf073a")
        let expected = hex("1c09bf5f 83df7e08 0280b050 b37e0e74")
        #expect(S2V.dbl(cmacZero) == expected)
    }

    @Test("Padding appends correct values per RFC 5297 Section 2.1")
    func correctPadding() {
        let data: [UInt8] = [0x74, 0x69, 0x6d, 0x65]
        let expected: [UInt8] = [
            0x74, 0x69, 0x6d, 0x65, 0x80, 0x00, 0x00, 0x00,
            0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        ]
        #expect(S2V.pad(data) == expected)
    }

    @Test("S2V computation matches RFC 5297 Appexdix A.1")
    func s2vComputeMatches() throws {
        let k1 = SymmetricKey(data: hex("fffefdfc fbfaf9f8 f7f6f5f4 f3f2f1f0 f0f1f2f3 f4f5f6f7 f8f9fafb fcfdfeff"))
        let ad = hex("10111213 14151617 18191a1b 1c1d1e1f 20212223 24252627")
        let plaintext = hex("11223344 55667788 99aabbcc ddee")

        let (tag, ciphertext) = try AESSIVCMAC256.seal(key: k1, plaintext: plaintext, associatedData: [ad])
        #expect(tag == hex("85632d07 c6e8f37f 950acd32 0a2ecc93"))
        #expect(ciphertext == hex("40c02b96 90c4dc04 daef7f6a fe5c"))
    }

    @Test("Open throws when given a tampered tag")
    func tamperedTag() throws {
        let key = SymmetricKey(size: .bits256)
        let (tag, ciphertext) = try AESSIVCMAC256.seal(key: key, plaintext: [0x00], associatedData: [])
        var tamperedTag = tag
        tamperedTag[0] ^= 0xff

        #expect(throws: SIVErrors.AuthenticationFailure.self) {
            try AESSIVCMAC256.open(key: key, tag: tamperedTag, ciphertext: ciphertext, associatedData: [])
        }

    }
}
