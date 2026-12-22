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

/// NTS record structures are used in the NTS-KE (Key Establishment) protocol.
///
/// These are used by both the client wishing to synchronise time in a secure
/// way, but also by servers in response. Somewhat similar to the way `NTPExtension`
/// is structured, each record comprises of a record type and length. Where it
/// differs is that the length is that only of payload and not of payload with
/// the header included, and that an additional 1 bit "critical" flag is set.
/// In our structure, the critical field is the first Boolean of each case.
///
/// - SeeAlso:
/// [IANA NTS Parameters](https://www.iana.org/assignments/nts/nts.xhtml)
public enum NTSRecord: Sendable, Hashable {

    /// Signal there is no further records
    ///
    /// No critical bit is set here as it must always be set to true.
    case endOfMessage

    /// Next Protocol Negotiation
    case ntsNPN(Bool, [NTSNPN])

    /// A given ``NTSError`` sent by servers in response to a request
    case ntsError(Bool, NTSError)

    /// Warnings like errors are also `UInt16`, but unlike errors none are actually defined
    /// within the specification.
    case ntsWarning(Bool, UInt16)

    /// Clients will signal which ``AEADNegotiationAlgorithm`` they support, servers will
    /// respond with a single preferred algorithm.
    case aeadAlgorithmNegotiation(Bool, [AEADNegotiationAlgorithm])

    /// In NTP and NTS, a cookie is session state that is given by clients from servers to
    /// hold state on which keys and their associated AEAD algorithm is being used. From
    /// the client side cookie's value is opaque, as the structure and content is determined
    /// by the server implementation.
    case cookie(Bool, [UInt8])

    /// The NTP server either requested to use by the client, or signalled by the server
    /// to be used with the associated cookie. This may be an IP address in a string
    /// format, or a host name.
    case serverNegotiation(Bool, String)

    /// The port for the associated server
    case portNegotiation(Bool, UInt16)

    /// The NTPv5 draft version supported by clients and servers. Unlike other fields its
    /// record value is not in line with the enum's `rawValue` but must be set to 0x4001.
    case ntpv5DraftVersion(Bool, String)

    /// The fall back when the type cannot be identified
    case unknownRecordType(Bool, UInt16, [UInt8])
}

/// Next Protocol Negotiation
///
/// Not to be confused with TLS's former extension of the same name, this describes which
/// NTP version should be used.
public enum NTSNPN: UInt16, Sendable, Hashable {
    case NTPv4 = 0
    case NTPv5Draft = 0x8001
}

extension NTSNPN {
    /// The NTPv5 draft implemented, sent in NTS-KE record 0x4001
    public static let v5DraftIdentity = "draft-ietf-ntp-ntpv5-09"
}

/// Error codes
public enum NTSError: UInt16, Sendable, Hashable {
    case unrecognizedCriticalRecord = 0
    case badRequest, internalServerError
}

/// AEAD Negotiation
/// - SeeAlso:
/// [IANA AEAD Parameters](https://www.iana.org/assignments/aead-parameters/aead-parameters.xhtml)
public enum AEADNegotiationAlgorithm: UInt16, Sendable, Hashable {
    case AEAD_AES_SIV_CMAC_256 = 15
    case AEAD_AES_SIV_CMAC_384 = 16
    case AEAD_AES_SIV_CMAC_512 = 17
}

public typealias NTSMessage = [NTSRecord]

extension NTSMessage {
    /// A very primitive request
    public static let `defaultRequest`: NTSMessage = [
        .ntsNPN(true, [.NTPv4]),
        .aeadAlgorithmNegotiation(false, [.AEAD_AES_SIV_CMAC_256]),
        .endOfMessage,
    ]

    public static let `defaultV5Request`: NTSMessage = [
        .ntsNPN(true, [.NTPv5Draft]),
        .aeadAlgorithmNegotiation(false, [.AEAD_AES_SIV_CMAC_256]),
        .endOfMessage,
    ]
}
