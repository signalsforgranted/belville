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
            config: NTSServerConfiguration(config: configReader, tlsConfig: .makeClientConfiguration())
        )
    }

    @Test("Negotiate supported protocol and algorithm")
    func successfulNegotiation() {
        let expectation: [NTSRecord] = [
            .ntsNPN(true, [.NTPv5Draft]),
            .aeadAlgorithmNegotiation(true, [.AEAD_AES_SIV_CMAC_256]),
            .endOfMessage,
        ]
        #expect(processor.handleRequest(expectation) == expectation)
    }

    @Test("Empty NPN when no supported protocols match")
    func noProtocolOverlap() {
        let response = processor.handleRequest([
            .ntsNPN(true, [.NTPv4]),
            .aeadAlgorithmNegotiation(true, [.AEAD_AES_SIV_CMAC_256]),
            .endOfMessage,
        ])
        #expect(
            response == [
                .ntsNPN(true, []),
                .aeadAlgorithmNegotiation(true, [.AEAD_AES_SIV_CMAC_256]),
                .endOfMessage,
            ]
        )
    }

    @Test("Empty AEAD when no support algorithm")
    func noSupportedAlgorithm() {
        let response = processor.handleRequest([
            .ntsNPN(true, [.NTPv5Draft]),
            .aeadAlgorithmNegotiation(true, [.AEAD_AES_SIV_CMAC_512]),
            .endOfMessage,
        ])
        #expect(
            response == [
                .ntsNPN(true, [.NTPv5Draft]),
                .aeadAlgorithmNegotiation(true, []),
                .endOfMessage,
            ]
        )
    }

    @Test("Missing NPN is invalid")
    func missingNpn() {
        let response = processor.handleRequest([
            .aeadAlgorithmNegotiation(true, [.AEAD_AES_SIV_CMAC_256]),
            .endOfMessage,
        ])
        #expect(response == [.ntsError(true, .badRequest), .endOfMessage])
    }

    @Test("Multiple NPN records are invalid")
    func multipleNpn() {
        let response = processor.handleRequest([
            .ntsNPN(true, [.NTPv4]),
            .ntsNPN(true, [.NTPv5Draft]),
            .aeadAlgorithmNegotiation(true, [.AEAD_AES_SIV_CMAC_256]),
            .endOfMessage,
        ])
        #expect(response == [.ntsError(true, .badRequest), .endOfMessage])
    }
    @Test("Multiple AEAD records are invalid")
    func multipleAEADs() {
        let response = processor.handleRequest([
            .ntsNPN(true, [.NTPv5Draft]),
            .aeadAlgorithmNegotiation(true, [.AEAD_AES_SIV_CMAC_256]),
            .aeadAlgorithmNegotiation(true, [.AEAD_AES_SIV_CMAC_384]),
            .endOfMessage,
        ])
        #expect(response == [.ntsError(true, .badRequest), .endOfMessage])
    }

}
