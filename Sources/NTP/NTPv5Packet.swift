/// Leap second indicator
///
/// Indicate if there is a known leap second being introduced in the immediate
/// future, or not. These may be inserted at 23:59:59 at the end of any calendar
/// month, but historically have only occurred in June and December.
///
/// > Note: In 2022 CGPM voted for new limits to be set on leap second insertion,
///         with the new limit being introduced before 2035. This may lead to
///         the need for this functionality in the future.
public struct LeapIndicator: RawRepresentable, Sendable, Hashable {
    public var rawValue: UInt8
    public static let normal = Self(rawValue: 0)
    public static let addSecond = Self(rawValue: 1)
    public static let subtractSecond = Self(rawValue: 2)
    public static let unknown = Self(rawValue: 3)
    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }
}

/// Modes
///
/// Modes in version 5 are reduced down to just unicast request and response,
/// as others present in version 4 (in particular mode 6) are associated with
/// various vulnerabilities.
public struct NTPv5Mode: RawRepresentable, Sendable, Hashable {
    public var rawValue: UInt8
    public static let request = Self(rawValue: 3)
    public static let response = Self(rawValue: 4)
    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }
}

/// Timescales
///
/// Version 5 introduces support for timescales (sometimes also known as time
/// standards) other than UTC, as well as the explicit signalling of
/// leap-smeared UTC. However the scale, start and end time of a smeared leap
/// second is not defined.
public struct NTPv5Timescale: RawRepresentable, Sendable, Hashable {
    public var rawValue: UInt8
    public static let UTC = Self(rawValue: 0)
    public static let TAI = Self(rawValue: 1)
    public static let UT1 = Self(rawValue: 2)
    public static let leapSmearedUTC = Self(rawValue: 3)
    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }
}

/// Flags used by both clients and servers
///
/// * Synchronized - Set by server when the server's clock is synchronized
/// * Interleaved - Used by clients to negotiate and servers to confirm that
///                 interleaved mode is in use.
/// * Authentication NAK - Used by servers to signify that authentication of the
///                 request has failed.
public struct NTPv5Flags: OptionSet, Sendable, Hashable {

    public var rawValue: UInt16
    public init(rawValue: UInt16) {
        self.rawValue = rawValue
    }

    static let synchronized = NTPv5Flags(rawValue: 1 >> 0)
    static let interleaved = NTPv5Flags(rawValue: 1 >> 2)
    static let authenticationNak = NTPv5Flags(rawValue: 1 >> 4)
}

/// Extension field type mapping
/// Any values in the experimental range (0xF000-0xFFFF) are up for negotiation,
/// this is also used by current NTPv5 draft documents as well!
///
/// See also: https://www.iana.org/assignments/ntp-parameters/ntp-parameters.xhtml
// TODO: Remove me, NTPExtension won't use this
public struct NTPExtensionType: RawRepresentable, Sendable, Hashable {
    public var rawValue: UInt16

    // NTS (RFC 8915)
    public static let uniqueIdentifier = Self(rawValue: 0x104)
    public static let ntsCookie = Self(rawValue: 0x204)
    public static let ntsCookiePlaceholder = Self(rawValue: 0x304)
    public static let ntxEncryptedField = Self(rawValue: 0x404)

    // Experiment block, these will eventually be removed/renamed
    public static let padding = Self(rawValue: 0xf501)
    public static let mac = Self(rawValue: 0xf502)
    public static let referenceIdRequest = Self(rawValue: 0xf503)
    public static let referenceIdResponse = Self(rawValue: 0xf504)
    public static let serverInfo = Self(rawValue: 0xf505)
    public static let referenceTimestamp = Self(rawValue: 0xf507)
    public static let monotonicReceiveTimestamp = Self(rawValue: 0xf508)
    public static let secondaryReceiveTimestamp = Self(rawValue: 0xf509)
    public static let draftIdentification = Self(rawValue: 0xf5ff)
    public init(rawValue: UInt16) {
        self.rawValue = rawValue
    }
}

/// An NTP packet may comprise of one or more extensions.
// TODO: Remove this as NTPExtension will replace it
public struct NTPv5Extension: Sendable, Hashable {
    public init(type: NTPExtensionType, data: [UInt8]) {
        self.type = type
        self.data = data
    }
    public var type: NTPExtensionType
    public var data: [UInt8]
}

public struct NTPv5Packet: Sendable, Hashable {
    public init(

        li: LeapIndicator,
        version: UInt8,
        mode: NTPv5Mode,
        stratum: UInt8,
        poll: Int8,
        precision: Int8,
        rootDelay: UInt32,  // TODO: time32 support
        rootDispersion: UInt32,
        timescale: NTPv5Timescale,
        era: UInt8,
        flags: NTPv5Flags,
        serverCookie: UInt64,
        clientCookie: UInt64,
        receiveTimestamp: UInt64,  // TODO: Timestamp 64 support
        transmitTimestamp: UInt64,
        extensions: [NTPExtension]?
    ) {
        self.li = li
        self.version = version
        self.mode = mode
        self.stratum = stratum
        self.poll = poll
        self.precision = precision
        self.rootDelay = rootDelay
        self.rootDispersion = rootDispersion
        self.timescale = timescale
        self.era = era
        self.flags = flags
        self.serverCookie = serverCookie
        self.clientCookie = clientCookie
        self.receiveTimestamp = receiveTimestamp
        self.transmitTimestamp = transmitTimestamp
        self.extensions = extensions
    }
    public var li: LeapIndicator
    public var version: UInt8
    public var mode: NTPv5Mode
    public var stratum: UInt8
    public var poll: Int8
    public var precision: Int8
    public var rootDelay: UInt32
    public var rootDispersion: UInt32
    public var timescale: NTPv5Timescale
    public var era: UInt8
    public var flags: NTPv5Flags
    public var serverCookie: UInt64
    public var clientCookie: UInt64
    public var receiveTimestamp: UInt64
    public var transmitTimestamp: UInt64
    public var extensions: [NTPExtension]?
}

extension NTPv5Packet {
    // Most of these values are required for a request packet, assuming that
    // UTC timescale and no interleaved mode and requested.
    public static let `default` = NTPv5Packet(
        li: .normal,
        version: 5,
        mode: .request,
        stratum: 0,
        poll: 0,
        precision: 0,
        rootDelay: 0,
        rootDispersion: 0,
        timescale: .UTC,
        era: 0,
        flags: NTPv5Flags([]),
        serverCookie: 0,
        clientCookie: 0,
        receiveTimestamp: 0,
        transmitTimestamp: 0,
        extensions: []
    )
}
