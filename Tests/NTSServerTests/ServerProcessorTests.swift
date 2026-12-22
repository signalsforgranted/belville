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
import NTS
import Testing

@testable import NTSServer

struct NTSServerProcessorTests {
    let processor: NTSServerProcessor

    init() {
        let provider = MutableInMemoryProvider(initialValues: [
            "ntske.host": "localhost",
            "ntske.port": 4460,
        ])
        let configReader = ConfigReader(provider: provider)
        self.processor = NTSServerProcessor(
            config: NTSServerConfiguration(
                config: configReader,
                cookieKey: .generate(),
                tlsConfig: .makeClientConfiguration()
            )
        )
    }

    @Test("Negotiate supported protocol and algorithm")
    func successfulNegotiation() {

        let outcome = processor.handleRequest([
            .ntsNPN(true, [.NTPv5Draft]),
            .aeadAlgorithmNegotiation(true, [.AEAD_AES_SIV_CMAC_256]),
            .ntpv5DraftVersion(false, NTSNPN.v5DraftIdentity),
            .endOfMessage,
        ])
        #expect(
            processor.buildResponse(outcome, cookies: []) == [
                .ntsNPN(true, [.NTPv5Draft]),
                .aeadAlgorithmNegotiation(true, [.AEAD_AES_SIV_CMAC_256]),
                .endOfMessage,
            ]
        )
    }

    @Test("Empty NPN when no supported protocols match")
    func noProtocolOverlap() {
        let outcome = processor.handleRequest([
            .ntsNPN(true, [.NTPv4]),
            .aeadAlgorithmNegotiation(true, [.AEAD_AES_SIV_CMAC_256]),
            .endOfMessage,
        ])
        #expect(
            processor.buildResponse(outcome, cookies: []) == [
                .ntsNPN(true, []),
                .aeadAlgorithmNegotiation(true, [.AEAD_AES_SIV_CMAC_256]),
                .endOfMessage,
            ]
        )
    }

    @Test("Empty AEAD when no support algorithm")
    func noSupportedAlgorithm() {
        let outcome = processor.handleRequest([
            .ntsNPN(true, [.NTPv5Draft]),
            .aeadAlgorithmNegotiation(true, [.AEAD_AES_SIV_CMAC_512]),
            .ntpv5DraftVersion(false, NTSNPN.v5DraftIdentity),
            .endOfMessage,
        ])
        #expect(
            processor.buildResponse(outcome, cookies: []) == [
                .ntsNPN(true, [.NTPv5Draft]),
                .aeadAlgorithmNegotiation(true, []),
                .endOfMessage,
            ]
        )
    }

    @Test("Missing NPN is invalid")
    func missingNpn() {
        let outcome = processor.handleRequest([
            .aeadAlgorithmNegotiation(true, [.AEAD_AES_SIV_CMAC_256]),
            .endOfMessage,
        ])
        #expect(processor.buildResponse(outcome, cookies: []) == [.ntsError(true, .badRequest), .endOfMessage])
    }

    @Test("Multiple NPN records are invalid")
    func multipleNpn() {
        let outcome = processor.handleRequest([
            .ntsNPN(true, [.NTPv4]),
            .ntsNPN(true, [.NTPv5Draft]),
            .aeadAlgorithmNegotiation(true, [.AEAD_AES_SIV_CMAC_256]),
            .endOfMessage,
        ])
        #expect(processor.buildResponse(outcome, cookies: []) == [.ntsError(true, .badRequest), .endOfMessage])
    }
    @Test("Multiple AEAD records are invalid")
    func multipleAEADs() {
        let outcome = processor.handleRequest([
            .ntsNPN(true, [.NTPv5Draft]),
            .aeadAlgorithmNegotiation(true, [.AEAD_AES_SIV_CMAC_256]),
            .aeadAlgorithmNegotiation(true, [.AEAD_AES_SIV_CMAC_384]),
            .endOfMessage,
        ])
        #expect(processor.buildResponse(outcome, cookies: []) == [.ntsError(true, .badRequest), .endOfMessage])
    }

}
