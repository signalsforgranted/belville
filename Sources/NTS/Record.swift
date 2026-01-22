/// NTS record structures are used in the NTS-KE (Key Establishment) protocol.
///
/// These are used by both the client wishing to synchronise time in a secure
/// way, but also by servers in response. Somewhat similar to the way ``NTPExtension``
/// is structured, each record comprises of a record type and length. Where it
/// differs is that the length is that only of payload and not of payload with
/// the header included, and that an additional 1 bit "critical" flag is set.
/// In our structure, the critical field is not added for now.
// TODO: Critical signal flagging?
public enum NTSRecord: Sendable, Hashable {

    /// Signal there is no further records
    case endOfMessage

    /// Next Protocol Negotiation
    case ntsNPN([NTSNPN])

    /// A given ``NTSError`` sent by servers in response to a request
    case ntsError(NTSError)

    /// Warnings like errors are also `UInt16`, but unlike errors none are actually defined
    /// within the specification.
    case ntsWarning(UInt16)

    /// Clients will signal which ``AEADNegotiationAlgorithm`` they support, servers will
    /// respond with a single preferred algorithm.
    case aeadAlgorithmNegotiation([AEADNegotiationAlgorithm])

    /// In NTP and NTS, a cookie is session state that is given by clients from servers to
    /// hold state on which keys and their associated AEAD algorithm is being used. From
    /// the client side cookie's value is opaque, as the structure and content is determined
    /// by the server implementation.
    case cookie([UInt8])

    /// The NTP server either requested to use by the client, or signalled by the server
    /// to be used with the associated cookie. This may be an IP address in a string
    /// format, or a host name.
    case serverNegotiation(String)

    /// The port for the associated server
    case portNegotiation(UInt16)

    /// The NTPv5 draft version supported by clients and servers. Unlike other fields its
    /// record value is not in line with the enum's `rawValue` but must be set to 0x4001.
    case ntpv5DraftVersion(String)
    
    /// The falll back when the type cannot be identified
    case unknownRecordType(UInt16, [UInt8])
}

/// Next Protocol Negotation
///
/// Not to be confused with TLS's former extension of the same name, this describes which
/// NTP version should be used.
/// - SeeAlso:
/// [IANA NTS Parameters](https://www.iana.org/assignments/nts/nts.xhtml)
public enum NTSNPN: UInt16, Sendable, Hashable {
    case NTPv4 = 0
    case NTPv5Draft = 0x8001
}

/// Error codes`
/// - SeeAlso:
/// [IANA NTS Parameters](https://www.iana.org/assignments/nts/nts.xhtml)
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
