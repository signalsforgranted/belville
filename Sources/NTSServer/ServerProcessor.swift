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

/// Process an incoming NTS-KE request
///
/// Like other processors in this project, no network interaction happens here, only
/// the required protocol logic.
public struct NTSServerProcessor: Sendable {
    let config: NTSServerConfiguration

    public let badRequest: [NTSRecord] = [.ntsError(true, .badRequest), .endOfMessage]
    public let internalServerErrorResponse: [NTSRecord] = [.ntsError(true, .internalServerError), .endOfMessage]

    public init(config: NTSServerConfiguration) {
        self.config = config
    }
}

/// Represents what was first selected based on the incoming request, to be handed off
/// in the response. As we have to split the processor into two parts, this carries state
/// between them.
public enum NTSNegotiation: Sendable {
    case badRequest
    case internalServerError
    case success(protocol: NTSNPN?, algorithm: AEADNegotiationAlgorithm?)
}

extension NTSServerProcessor {

    /// Process an incoming NTS request
    ///
    /// - Parameters:
    ///   - req: The incoming NTS request
    /// - Returns: The negotiated request parameters
    public func handleRequest(_ req: [NTSRecord]) -> NTSNegotiation {
        var offeredProtocols: [NTSNPN]?
        var offeredDraft: String?
        var offeredAlgorithms: [AEADNegotiationAlgorithm]?

        for record in req {
            switch record {
            case .ntsNPN(_, let protocols):
                // An NPN record MUST only occur once
                guard offeredProtocols == nil else { return .badRequest }
                offeredProtocols = protocols
            case .aeadAlgorithmNegotiation(_, let algorithms):
                guard offeredAlgorithms == nil else { return .badRequest }
                offeredAlgorithms = algorithms
            case .ntpv5DraftVersion(_, let draft):
                offeredDraft = draft
            default: break
            }
        }

        // If the NPN has not be set, error as it MUST be present
        guard let offeredProtocols else { return .badRequest }

        // If NTPv4 is offered, AEAD is mandatory
        guard !offeredProtocols.contains(.NTPv4) || offeredAlgorithms != nil else { return .badRequest }

        let candidates = offeredProtocols.filter { $0 != .NTPv5Draft || offeredDraft == NTSNPN.v5DraftIdentity }

        return .success(
            protocol: candidates.first(where: self.config.supportedProtocols.contains),
            algorithm: (offeredAlgorithms ?? []).first(where: self.config.supportedAlgorithms.contains)
        )
    }

    /// Build an NTS response based on the negotiated values
    ///
    /// - Parameters:
    ///   - outcome: Negotiated values
    ///   - cookies: Cookie data taken from the TLS handshake
    /// - Returns: An NTS response payload
    public func buildResponse(_ outcome: NTSNegotiation, cookies: [[UInt8]]) -> [NTSRecord] {
        switch outcome {
        case .badRequest:
            return self.badRequest
        case .internalServerError:
            return self.internalServerErrorResponse
        case .success(let selectedProtocol, let algorithm):
            var response: [NTSRecord] = [
                .ntsNPN(true, selectedProtocol.map { [$0] } ?? []),
                .aeadAlgorithmNegotiation(true, algorithm.map { [$0] } ?? []),
            ]
            response.append(contentsOf: cookies.map { .cookie(false, $0) })
            response.append(.endOfMessage)
            return response
        }
    }
}
