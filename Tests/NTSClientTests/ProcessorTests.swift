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

import NTS
import Testing

@testable import NTSClient

struct NTSClientProcessorTests {

    static let cookie: [UInt8] = [0x62, 0x65, 0x6c, 0x76, 0x69, 0x6c, 0x6c, 0x65]

    let processor: NTSClientProcessor

    init() {
        self.processor = NTSClientProcessor(config: NTSClientConfiguration(host: "belville.example"))
    }

    private func response(with extra: [NTSRecord] = []) -> [NTSRecord] {
        [
            .ntsNPN(true, [.NTPv5Draft]),
            .aeadAlgorithmNegotiation(true, [.AEAD_AES_SIV_CMAC_256]),
            .cookie(false, Self.cookie),
        ] + extra + [.endOfMessage]
    }

    private func negotiated(
        cookies: [[UInt8]] = [Self.cookie],
        ntpHost: String? = nil,
        ntpPort: UInt16? = nil,
    ) -> NTSClientNegotiation {
        .success(
            NTSNegotiatedParameters(
                selectedProtocol: .NTPv5Draft,
                aeadAlgorithm: .AEAD_AES_SIV_CMAC_256,
                cookies: cookies,
                ntpHost: ntpHost,
                ntpPort: ntpPort
            )
        )
    }

    @Test("Missing AEAD record is invalid")
    func missingAEAD() {
        let res: [NTSRecord] = [
            .ntsNPN(true, [.NTPv4]),
            .cookie(false, Self.cookie),
            .endOfMessage,
        ]
        #expect(processor.handleResponse(res) == .invalidResponse)
    }

    @Test("Response must have cookies")
    func missingCookies() {
        let res: [NTSRecord] = [
            .ntsNPN(true, [.NTPv5Draft]),
            .aeadAlgorithmNegotiation(true, [.AEAD_AES_SIV_CMAC_256]),
            .endOfMessage,
        ]
        #expect(processor.handleResponse(res) == .invalidResponse)
    }

    @Test("Multiple server and port records are invalid")
    func multipleServerAndPortRecords() {
        let servers: [NTSRecord] = [
            .serverNegotiation(false, "a.example"),
            .serverNegotiation(false, "b.example"),
        ]
        #expect(processor.handleResponse(response(with: servers)) == .invalidResponse, "Multiple servers")
        let ports: [NTSRecord] = [
            .portNegotiation(false, 1123),
            .portNegotiation(false, 2223),
        ]
        #expect(processor.handleResponse(response(with: ports)) == .invalidResponse, "Multiple ports")
    }

    @Test("Unknown record types are handled correctly")
    func unknownRecords() {
        let nonCritical: [NTSRecord] = [.unknownRecordType(false, 0xfffe, [0x44, 0x55, 0x54, 0x31])]
        #expect(processor.handleResponse(response(with: nonCritical)) == negotiated(), "Without critical bit")

        let critical: [NTSRecord] = [.unknownRecordType(true, 0xffce, [0x44, 0x55, 0x54, 0x31])]
        #expect(processor.handleResponse(response(with: critical)) == .invalidResponse, "With critical bit")
    }
}
