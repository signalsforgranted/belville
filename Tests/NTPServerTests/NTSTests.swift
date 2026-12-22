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
import NTPClient
import NTS
import NTSCrypto
import Testing

@testable import NTPServer
@testable import NTSClient

struct NTPServerNTSTests {

    let mainKey = NTSCookieKey.generate()
    let c2sKey = Array(repeating: UInt8(0x11), count: 32)
    let s2cKey = Array(repeating: UInt8(0x33), count: 32)

    var session: NTSCookiePlaintext {
        NTSCookiePlaintext(
            npn: .NTPv5Draft,
            algorithm: .AEAD_AES_SIV_CMAC_256,
            serverToClientKey: s2cKey,
            clientToServerKey: c2sKey
        )
    }

    func boilerplateRequest(placeholders: Int = 0) throws -> NTPResultPacket {
        let cookie = try NTSCookie.seal(key: mainKey, plaintext: session)

        var extensions: [NTPExtension] = [.uniqueIdentifier([0, 1, 2, 3]), .ntsCookie(cookie)]
        extensions += Array(repeating: .ntsCookiePlaceholder(4), count: placeholders)
        var packet = NTPPacket.v5Request
        packet.extensions = extensions

        var buffer = ByteBufferAllocator().buffer(capacity: 1024)
        try NTPEncoder.writePacket(packet, to: &buffer)
        let associatedData = buffer.readBytes(length: buffer.readableBytes) ?? []
        let auth = try NTSExtensions.sealAuthenticator(
            plaintextExtensions: [],
            associatedData: associatedData,
            key: c2sKey
        )

        packet.extensions!.append(auth)
        return NTPResultPacket(packet: packet, associatedData: associatedData)
    }

    @Test("Request without NTS passes through")
    func plainNTPPassesThrough() throws {
        let packet = NTPPacket.v5Request
        let request = NTPResultPacket(packet: packet, associatedData: nil)
        let handled = NTPServer.openNTSRequest(request, cookieKey: mainKey)
        #expect(handled?.session == nil)
        #expect(handled?.packet.packet == packet)
    }

    @Test("NTS request opens")
    func validNTSRequestOpens() throws {
        let request = NTPServer.openNTSRequest(try boilerplateRequest(placeholders: 2), cookieKey: mainKey)
        #expect(request?.session?.clientToServerKey == c2sKey)
        #expect(request?.cookies == 3, "2 placeholders inserted + 1")
    }

    @Test("Requests without a cookie key are dropped")
    func noCookieKeyIsDropped() throws {
        #expect(NTPServer.openNTSRequest(try boilerplateRequest(), cookieKey: nil) == nil)
    }

    @Test("Tampered request fails authentication")
    func tamperedRequest() throws {
        let request = try boilerplateRequest()
        guard case .ntsAuthenticator(let nonce, var ciphertext) = request.packet.extensions!.last! else {
            Issue.record("NTS Authenticator record not present at the end of the request!")
            return
        }
        ciphertext[ciphertext.count - 1] ^= 0xff
        var tampered = request.packet
        tampered.extensions![tampered.extensions!.count - 1] = .ntsAuthenticator(nonce: nonce, ciphertext: ciphertext)
        let tamperedRequest = NTPResultPacket(packet: tampered, associatedData: request.associatedData)
        #expect(NTPServer.openNTSRequest(tamperedRequest, cookieKey: mainKey) == nil)
    }

    @Test("Test seal and open combined")
    func sealAndOpen() throws {
        let opened = try #require(NTPServer.openNTSRequest(try boilerplateRequest(), cookieKey: mainKey))

        let response = NTPPacket.v5Request
        if case .v5(var fields) = response.version {
            fields.mode = .response
        }
        var buffer = ByteBufferAllocator().buffer(capacity: 1024)
        try NTPEncoder.writePacket(response, to: &buffer)
        let expectedAssociatedData = buffer.readBytes(length: buffer.readableBytes) ?? []

        let sealed = try NTPServer.sealNTSResponse(
            response,
            session: opened.session,
            cookieCount: opened.cookies,
            cookieKey: mainKey
        )
        let decrypted = NTSExtensions.openAuthenticator(
            extensions: sealed.extensions,
            associatedData: expectedAssociatedData,
            key: s2cKey
        )
        #expect(decrypted?.count == 1)
    }

    @Test("A client generated NTS request opens after a round trip")
    func clientRequestRoundTrip() throws {
        let cookie = try NTSCookie.seal(key: mainKey, plaintext: session)
        let material = NTSRequestMaterial(
            cookie: cookie,
            placeholders: 0,
            session: NTSSession(
                parameters: NTSNegotiatedParameters(
                    selectedProtocol: .NTPv5Draft,
                    aeadAlgorithm: .AEAD_AES_SIV_CMAC_256,
                    cookies: [cookie],
                    ntpHost: nil,
                    ntpPort: nil
                ),
                clientToServerKey: c2sKey,
                serverToClientKey: s2cKey,
                ntsKeServerAddress: try SocketAddress(ipAddress: "127.0.0.1", port: 4460)
            ),
        )
        let processor = NTPClientProcessor(NTPClientOptions())
        let (request, _) = try processor.buildNTSRequest(clientCookie: 0x1234, material: material)

        var buffer = ByteBufferAllocator().buffer(capacity: 1024)
        try NTPEncoder.writePacket(request, to: &buffer)
        let parsed = try NTPParser.parse(buffer)

        let opened = NTPServer.openNTSRequest(parsed, cookieKey: mainKey)
        #expect(opened != nil)
        #expect(opened?.cookies == 1)
        #expect(opened?.session?.clientToServerKey == c2sKey)
    }
}
