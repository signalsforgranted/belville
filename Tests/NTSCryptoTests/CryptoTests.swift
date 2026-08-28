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

    @Test("Double block matches vectors in RFC 5297 Appendix A.1")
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

    @Test("Invalid key size throws exception")
    func invalidKeySize() {
        let wonkyKey = SymmetricKey(data: [0xff])
        let plaintext: [UInt8] = [0x62, 0x65, 0x6c, 0x6c, 0x76, 0x69, 0x6c, 0x6c, 0x65]
        let ad: [UInt8] = [0x67, 0x72, 0x65, 0x65, 0x6e, 0x77, 0x69, 0x63, 0x68]
        #expect(throws: SIVErrors.InvalidKeySize.self) {
            _ = try AESSIVCMAC256.seal(key: wonkyKey, plaintext: plaintext, associatedData: [ad])
        }

        #expect(throws: SIVErrors.InvalidKeySize.self) {
            _ = try AESSIVCMAC256.open(key: wonkyKey, tag: ad, ciphertext: plaintext)
        }
    }

    @Test("S2V computation matches RFC 5297 Appendix A.1")
    func s2vComputeMatches() throws {
        let key = SymmetricKey(data: hex("fffefdfc fbfaf9f8 f7f6f5f4 f3f2f1f0 f0f1f2f3 f4f5f6f7 f8f9fafb fcfdfeff"))
        let ad = hex("10111213 14151617 18191a1b 1c1d1e1f 20212223 24252627")
        let plaintext = hex("11223344 55667788 99aabbcc ddee")

        let (tag, ciphertext) = try AESSIVCMAC256.seal(key: key, plaintext: plaintext, associatedData: [ad])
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

    @Test("Open recovers original plaintext from seal")
    func sivRoundTrip() throws {
        let key = SymmetricKey(size: .bits256)
        let plaintext: [UInt8] = [0x62, 0x65, 0x6c, 0x6c, 0x76, 0x69, 0x6c, 0x6c, 0x65]
        let ad: [UInt8] = [0x67, 0x72, 0x65, 0x65, 0x6e, 0x77, 0x69, 0x63, 0x68]
        let (tag, ciphertext) = try AESSIVCMAC256.seal(key: key, plaintext: plaintext, associatedData: [ad])
        let recovered = try AESSIVCMAC256.open(key: key, tag: tag, ciphertext: ciphertext, associatedData: [ad])
        #expect(recovered == plaintext)
    }

    @Test("Seal matches RFC 5297 Appendix A.2 (nonce-based, xorEnd)")
    func sealMatchesNonceBasedVector() throws {
        let key = SymmetricKey(data: hex("7f7e7d7c 7b7a7978 77767574 73727170 40414243 44454647 48494a4b 4c4d4e4f"))
        let ad1 = hex("00112233 44556677 8899aabb ccddeeff deaddada deaddada ffeeddcc bbaa9988 77665544 33221100")
        let ad2 = hex("10203040 50607080 90a0")
        let nonce = hex("09f91102 9d74e35b d84156c5 635688c0")
        let plaintext = hex(
            "74686973 20697320 736f6d65 20706c61 696e7465 78742074 6f20656e 63727970 74207573 696e6720 5349562d 414553"
        )

        let (tag, ciphertext) = try AESSIVCMAC256.seal(
            key: key,
            plaintext: plaintext,
            associatedData: [ad1, ad2, nonce]
        )
        let expected = hex(
            "cb900f2f ddbe4043 26601965 c889bf17 dba77ceb 094fa663 b7a3f748 ba8af829 ea64ad54 4a272e9c 485b62a3 fd5c0d"
        )
        #expect(tag == hex("7bdb6e3b 432667eb 06f4d14b ff2fbd0f"))
        #expect(ciphertext == expected)
    }
}
