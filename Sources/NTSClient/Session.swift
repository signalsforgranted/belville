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

import NIOCore

/// State of a successful NTS-KE negotiation.
public struct NTSSession: Sendable {
    /// Negotiated parameters with the NTS-KE server
    public let parameters: NTSNegotiatedParameters

    /// Key used for requests sent to the NTP server
    public let clientToServerKey: [UInt8]

    /// Key used to verify responses from the NTP server
    public let serverToClientKey: [UInt8]

    /// The original address the NTS-KE server was reached on
    ///
    /// When an NTS-KE server does not name a specific NTP server, the client
    /// can assume that the NTP server is available at the same IP address.
    public let ntsKeServerAddress: SocketAddress
}

public struct NTSRequestMaterial: Sendable {
    public let cookie: [UInt8]
    public let placeholders: Int
    public let session: NTSSession
}

/// Holds state of an NTS session and any unused cookies.
public actor NTSSessionStore {
    private let client: NTSClient
    private var session: NTSSession?
    private var cookies: [[UInt8]]

    public init(client: NTSClient) {
        self.client = client
        self.cookies = []
    }
}

extension NTSSessionStore {

    /// Take a cookie for a request
    /// - Returns: Material for one request including cookie and number of placeholders, or `nil` when no
    ///            unused cookies are left.
    public func take() -> NTSRequestMaterial? {
        guard let session = self.session, !cookies.isEmpty else { return nil }
        let cookie = self.cookies.removeFirst()
        return NTSRequestMaterial(cookie: cookie, placeholders: max(0, 7 - cookies.count), session: session)
    }

    /// Store cookies provided by a response from the NTP server.
    public func store(cookies: [[UInt8]]) { self.cookies.append(contentsOf: cookies) }

    /// Refill the cookie jar with more cookies and update session state after an NTS-KE request has been performed.
    public func refill(with session: NTSSession) {
        self.session = session
        self.cookies = session.parameters.cookies
    }

    /// Material for one request, making a call back to the NTS-KE server if there is no more unused cookies.
    /// - Throws: If a call to the NTS-KE server is made and fails
    public func material() async throws -> NTSRequestMaterial {
        if let material = self.take() { return material }
        self.refill(with: try await self.client.handshake())
        guard let material = self.take() else { throw NTSClientErrors.NoCookiesAvailable() }
        return material
    }
}
