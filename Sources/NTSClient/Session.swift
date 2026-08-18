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
