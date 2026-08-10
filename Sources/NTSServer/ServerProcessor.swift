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

import NTS

/// Process an incoming NTS-KE request
///
/// Like other processors in this project, no network interaction happens here, only
/// the required protocol logic.
public struct NTSServerProcessor: Sendable {
    let config: NTSServerConfiguration

    public init(config: NTSServerConfiguration) {
        self.config = config

    }
}

extension NTSServerProcessor {

    /// Process an incoming NTS request
    ///
    /// - Parameters:
    ///     - req: The incoming NTS request
    /// - Returns: A response
    public func handleRequest(_ req: [NTSRecord]) -> [NTSRecord] {

        var offeredProtocols: [NTSNPN]?
        var offeredAlgorithms: [AEADNegotiationAlgorithm]?

        for record in req {
            switch record {
            case .ntsNPN(_, let protocols):
                // An NPN record MUST only occur once
                guard offeredProtocols == nil else {
                    return [.ntsError(true, .badRequest), .endOfMessage]
                }
                offeredProtocols = protocols
            case .aeadAlgorithmNegotiation(_, let algorithms):
                // TODO: Check the protocol, MUST only for NTPv4
                guard offeredAlgorithms == nil else {
                    return [.ntsError(true, .badRequest), .endOfMessage]
                }
                offeredAlgorithms = algorithms
            // TODO: fill in all other types
            default: break
            }
        }

        // If the NPN has not be set, error as it MUST be present
        guard let offeredProtocols else {
            return [.ntsError(true, .badRequest), .endOfMessage]
        }

        let selectedProtocol = offeredProtocols.first(where: self.config.supportedProtocols.contains)
        let selectedAlgorithm = (offeredAlgorithms ?? []).first(where: self.config.supportedAlgorithms.contains)

        var response: [NTSRecord] = [
            .ntsNPN(true, selectedProtocol.map { [$0] } ?? []),
            .aeadAlgorithmNegotiation(true, selectedAlgorithm.map { [$0] } ?? []),
        ]

        response.append(.endOfMessage)
        return response
    }
}
