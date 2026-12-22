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

/// Negotiated parameters of a successful NTS-KE exchange.
///
/// Sessions keys are deliberately not included as they come from the TLS handshake,
/// which the processor does not access by design.
public struct NTSNegotiatedParameters: Sendable, Hashable {
    /// The NTP protocol to use for the connection
    public let selectedProtocol: NTSNPN

    /// The AEAD algorithm negotiated for the connection
    public let aeadAlgorithm: AEADNegotiationAlgorithm

    /// Cookies used with the NTP server
    public let cookies: [[UInt8]]

    /// The NTP server host name or IP address
    // TODO: Should this use another identifier, especially in the case of pools?
    public let ntpHost: String?

    /// NTP server port - if this is `nil`, assume the default port number of 123.
    public let ntpPort: UInt16?

}

/// The result of processing a response from a NTS-KE server.
public enum NTSClientNegotiation: Sendable, Hashable {

    /// The server responded with an error of some kind
    case serverError(NTSError)

    /// The response appears to be in violation of RFC 8915 and cannot be used
    case invalidResponse

    /// The server has no common protocol or AEAD algorithm
    case noCommonParameters

    /// Client and server successfully negotiated
    case success(NTSNegotiatedParameters)
}

public struct NTSClientProcessor: Sendable {

    let config: NTSClientConfiguration

    public init(config: NTSClientConfiguration) {
        self.config = config
    }
}

extension NTSClientProcessor {

    /// - Returns: An NTS request payload based on configured parameters.
    public func buildRequest() -> [NTSRecord] {
        var records: [NTSRecord] = [
            .ntsNPN(true, self.config.offeredProtocols),
            .aeadAlgorithmNegotiation(false, self.config.offeredAlgorithms),
        ]
        if self.config.offeredProtocols.contains(.NTPv5Draft) {
            records.append(.ntpv5DraftVersion(false, NTSNPN.v5DraftIdentity))
        }
        return records + [.endOfMessage]
    }

    /// Process a response from a server.
    ///
    /// - Parameter res: The parsed NTS message.
    /// - Returns: Negotiated parameters on success, or error case with reason.
    public func handleResponse(_ res: [NTSRecord]) -> NTSClientNegotiation {
        var selectedProtocol: NTSNPN?
        var selectedAlgorithm: AEADNegotiationAlgorithm?
        var cookies: [[UInt8]] = []
        var server: String?
        var port: UInt16?
        var offeredNPN = false
        var offeredAlgorithm = false

        for record in res {
            switch record {
            case .ntsError(_, let error):
                return .serverError(error)
            case .ntsWarning:
                // We do not support the handling of warnings, so treat them as invalid and error
                return .invalidResponse
            case .ntsNPN(_, let npnProtocol):
                // NPN MUST occur exactly once.
                guard !offeredNPN else { return .invalidResponse }
                offeredNPN = true
                guard npnProtocol.allSatisfy(self.config.offeredProtocols.contains) else {
                    return .invalidResponse
                }
                selectedProtocol = self.config.offeredProtocols.first(where: npnProtocol.contains)
            case .aeadAlgorithmNegotiation(_, let offeredAlgorithms):
                // AEAD Algorithm MUST only occur once.
                guard !offeredAlgorithm, offeredAlgorithms.count <= 1 else { return .invalidResponse }
                offeredAlgorithm = true
                guard let selected = offeredAlgorithms.first else { break }
                guard self.config.offeredAlgorithms.contains(selected) else { return .invalidResponse }
                selectedAlgorithm = selected
            case .cookie(_, let cookie):
                cookies.append(cookie)
            case .serverNegotiation(_, let offeredServer):
                // Only one server should be presented to prevent confusion
                guard server == nil else { return .invalidResponse }
                server = offeredServer
            case .portNegotiation(_, let offeredPort):
                guard port == nil else { return .invalidResponse }
                port = offeredPort
            case .ntpv5DraftVersion:
                // TOOD: Negotiate on the basis of which draft we support
                continue
            case .endOfMessage:
                break
            case .unknownRecordType(let criticalFlag, _, _):
                if criticalFlag { return .invalidResponse }
            }
        }

        // Check required variables are set by the end of the switch before we finalise the negotiation
        guard offeredNPN else { return .invalidResponse }
        guard let selectedProtocol else { return .noCommonParameters }

        // No match for algorithm
        guard offeredAlgorithm else { return .invalidResponse }
        guard let selectedAlgorithm else { return .noCommonParameters }

        // At least one cookie must be sent
        guard !cookies.isEmpty else { return .invalidResponse }

        return .success(
            NTSNegotiatedParameters(
                selectedProtocol: selectedProtocol,
                aeadAlgorithm: selectedAlgorithm,
                cookies: cookies,
                ntpHost: server,
                ntpPort: port
            )
        )

    }
}
