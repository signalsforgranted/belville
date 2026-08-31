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

/// NTP Protocol
///
/// Only the first few fields are common between NTP versions 4 and 5.
public protocol NTPPacket: Sendable {

    /// Leap second indicator
    var leapIndicator: LeapIndicator { get set }

    /// NTP version
    var version: UInt8 { get set }

    /// Minimum polling period
    var poll: Int8 { get set }

    /// Reported precision of the timestamps in the message
    var precision: Int8 { get set }
}

/// Common requirements for a version's mode field.
public protocol NTPMode: RawRepresentable, Sendable, Equatable {}

/// Leap second indicator
///
/// Indicate if there is a known leap second being introduced in the immediate future, or not. These
/// may be inserted at 23:59:59 at the end of any calendar month, but historically have only
/// occurred in June and December.
///
/// - Note: In 2022 CGPM voted for new limits to be set on leap second insertion, with the new limit
///         being introduced before 2035. This may lead to the removal of this signal in the
///         protocol in the future.
public struct LeapIndicator: RawRepresentable, Sendable, Equatable {

    /// The raw wire value.
    public var rawValue: UInt8

    /// There is currently no leap second.
    public static let normal = Self(rawValue: 0)

    /// An additional second will be inserted.
    public static let addSecond = Self(rawValue: 1)

    /// A second will be subtracted.
    public static let subtractSecond = Self(rawValue: 2)

    /// Upcoming leap second status is unknown.
    public static let unknown = Self(rawValue: 3)

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    /// Whether the sender's clock is synchronised.
    ///
    /// True for all values except ``unknown``, which the server sends when it has no
    /// time source.
    public var isSynchronised: Bool { self != .unknown }
}

// TODO: Do logic to handle String vs IPv4 vs. MD5 (used for IPv6 addresses and NTPv5 ref's) /
//Reference ID
///
/// Identifies where a server sources time from. On a stratum 1 server acquiring time from a non-NTP
/// source such as GNSS, this is sent as part of an NTPv4 response, or used in NTPv5 separately to
/// check within a ``BloomFilter`` if there is a synchronisation loop.
///
/// - SeeAlso:
///   - [IANA NTP Parameters Registry](https://www.iana.org/assignments/ntp-parameters/ntp-parameters.xhtml)
public typealias ReferenceID = String

// MARK: - NTP Version 4

/// NTP version 4 modes
public struct NTPv4Mode: NTPMode {

    /// The raw wire value.
    public var rawValue: UInt8

    /// Symmetric Active.
    public static let symmetricActive = Self(rawValue: 1)

    /// Symmetric Passive.
    ///
    /// - Note: An active association mode can potentially also set this value.
    public static let symmetricPassive = Self(rawValue: 2)

    /// Request for time.
    public static let request = Self(rawValue: 3)

    /// Unicast response from a server.
    public static let response = Self(rawValue: 4)

    /// Broadcast mode, intended for multicast networks.
    public static let broadcast = Self(rawValue: 5)

    /// "Monitor" or Control mode
    ///
    /// - Note: As this type has a history with NTP based DDoS attacks,
    ///         it has largely fallen out of use.
    public static let control = Self(rawValue: 6)

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }
}

/// Kiss-o'-Death Codes
///
/// - SeeAlso:
///   - [IANA NTP Parameters Registry](https://www.iana.org/assignments/ntp-parameters/ntp-parameters.xhtml)
public typealias NTPv4KissOfDeathCode = String

/// NTP version 4 packet
public struct NTPv4Packet: Sendable, Equatable {

    /// Leap second indicator.
    ///
    /// In requests this must be set to 0 (normal). Servers may send notice to insert a leap second,
    /// remove a second, or do not know the current upcoming leap second status.
    public var leapIndicator: LeapIndicator

    /// Version of the NTP protocol (4)
    public var version: UInt8

    /// Message Mode
    public var mode: NTPv4Mode

    /// Stratum of the server
    ///
    /// In requests this is always 0. Servers may set the following values:
    ///
    /// | Stratum | Value                                                            |
    /// |---------|------------------------------------------------------------------|
    /// |    0    | Server is not available for synchronisation.                     |
    /// |    1    | Server derives time from a non-NTP time source (e.g. GPS)        |
    /// |   2-15  | Server derives time from other NTP source(s).                    |
    /// |   > 15  | Clients should not synchronise, unless explicitly configured to. |
    ///
    public var stratum: UInt8

    /// Minimum polling interval.
    ///
    /// A value of 127 from a server is a polite request to not send any further requests.
    public var poll: Int8

    /// Reported precision of the timestamps in the message.
    public var precision: Int8

    /// Server's root delay.
    public var rootDelay: ShortTime

    /// Server's root dispersion.
    public var rootDispersion: ShortTime

    /// Reference ID
    ///
    /// This value can be:
    /// * An IANA registered value as ASCII text
    /// * A non-IANA registered ASCII text value
    /// * An IP version 4 address
    /// * A concatenated MD5 of an IP version 6 address
    public var referenceId: UInt32

    /// Time when the system clock was last set or correct.
    public var referenceTimestamp: Timestamp64

    /// Time when the client transmitted the request.
    public var originTimestamp: Timestamp64

    /// Time when the server received the request.
    public var receiveTimestamp: Timestamp64

    /// The timestamp when the server sent the response out.
    public var transmitTimestamp: Timestamp64

    /// NTP Extensions that are sent/received on the wire.
    public var extensions: [NTPExtension]?

    /// NTP Extensions decrypted and authenticated from an NTS Authenticator Extension Field.
    ///
    /// Note that cryptography is not handled in this module.
    public var protectedExtensions: [NTPExtension]?

    public init(
        leapIndicator: LeapIndicator,
        version: UInt8,
        mode: NTPv4Mode,
        stratum: UInt8,
        poll: Int8,
        precision: Int8,
        rootDelay: ShortTime,
        rootDispersion: ShortTime,
        referenceId: UInt32,
        referenceTimestamp: Timestamp64,
        originTimestamp: Timestamp64,
        receiveTimestamp: Timestamp64,
        transmitTimestamp: Timestamp64,
        extensions: [NTPExtension]?,
        protectedExtensions: [NTPExtension]?
    ) {
        self.leapIndicator = leapIndicator
        self.version = version
        self.mode = mode
        self.stratum = stratum
        self.poll = poll
        self.precision = precision
        self.rootDelay = rootDelay
        self.rootDispersion = rootDispersion
        self.referenceId = referenceId
        self.referenceTimestamp = referenceTimestamp
        self.originTimestamp = originTimestamp
        self.receiveTimestamp = receiveTimestamp
        self.transmitTimestamp = transmitTimestamp
        self.extensions = extensions
        self.protectedExtensions = protectedExtensions
    }
}

extension NTPv4Packet: NTPPacket {
    public static let `default` = NTPv4Packet(
        leapIndicator: .normal,
        version: 4,
        mode: .request,
        stratum: 0,
        poll: 0,
        precision: 0,
        rootDelay: ShortTime(.zero),
        rootDispersion: ShortTime(.zero),
        referenceId: 0,
        referenceTimestamp: Timestamp64(.zero),
        originTimestamp: Timestamp64(.zero),
        receiveTimestamp: Timestamp64(.zero),
        transmitTimestamp: Timestamp64(.zero),
        extensions: [],
        protectedExtensions: nil,
    )
}

// MARK: - NTP Version 5

/// Modes
///
/// Modes in version 5 are reduced down to just unicast request and response, as others present in
/// version 4 (in particular mode 6) are associated with various vulnerabilities.
public struct NTPv5Mode: NTPMode {
    public var rawValue: UInt8

    /// Request from a client.
    public static let request = Self(rawValue: 3)

    /// Response from a server.
    public static let response = Self(rawValue: 4)

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }
}

/// Timescales
///
/// Version 5 introduces support for timescales (sometimes also known as time standards) other than
/// UTC, as well as the explicit signalling of leap-smeared UTC. However the scale, start and end
/// time of a smeared leap second is not defined.
public struct NTPv5Timescale: RawRepresentable, Sendable {
    public var rawValue: UInt8

    /// Coordinated Universal Time (UTC).
    ///
    /// Don't confuse this with the timezone.
    public static let UTC = Self(rawValue: 0)

    /// International Atomic Time (TAI).
    public static let TAI = Self(rawValue: 1)

    /// Universal Time (UT1).
    public static let UT1 = Self(rawValue: 2)

    /// Leap-smeared UTC.
    ///
    /// - Note: NTP does not signal the scale of which leap smearing occurs.
    public static let leapSmearedUTC = Self(rawValue: 3)

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    /// Initialise from a string value
    ///
    /// This is useful when a timescale is defined from configuration.
    public init(timescale: String) throws {
        switch timescale {
        case "UTC": self.rawValue = 0
        case "TAI": self.rawValue = 1
        case "UT1": self.rawValue = 2
        case "leapSmearedUTC": self.rawValue = 3
        default:
            throw NTPErrors.UnknownTimescale()
        }
    }
}

extension NTPv5Timescale: CustomStringConvertible, Equatable {

    /// A readable name for the timescale.
    public var description: String {
        switch self {
        case .TAI:
            return "TAI"
        case .UTC:
            return "UTC"
        case .UT1:
            return "UT1"
        case .leapSmearedUTC:
            return "Leap-smeared UTC"
        default:
            return "Unknown(\(rawValue))"
        }
    }
}

/// Flags used by both clients and servers
public struct NTPv5Flags: OptionSet, Sendable {

    public var rawValue: UInt16

    /// `Synchronized` - set by server when the server's clock is synchronised.
    public static let synchronized = NTPv5Flags(rawValue: 0x1)

    /// Interleaved - Used by clients to negotiate and servers to confirm that interleaved mode is in use.
    public static let interleaved = NTPv5Flags(rawValue: 0x2)

    /// Authentication NAK - Used by servers to signify that authentication of the request has failed.
    public static let authenticationNak = NTPv5Flags(rawValue: 0x4)

    public init(rawValue: UInt16) {
        self.rawValue = rawValue
    }
}

/// NTP version 5 packet
public struct NTPv5Packet: NTPPacket, Sendable, Equatable {

    /// Leap second indicator.
    ///
    /// In requests this must be set to 0 (normal). Servers may send notice to insert a leap second,
    /// remove a second, or do not know the current upcoming leap second status.
    public var leapIndicator: LeapIndicator

    /// Version of the NTP protocol (5)
    public var version: UInt8

    /// Message Mode
    public var mode: NTPv5Mode

    /// Stratum of the server
    ///
    /// In requests this is always 0. Servers may set the following values:
    ///
    /// | Stratum | Value                                                            |
    /// |---------|------------------------------------------------------------------|
    /// |    0    | Server is not available for synchronisation.                     |
    /// |    1    | Server derives time from a non-NTP time source (e.g. GPS)        |
    /// |   2-15  | Server derives time from other NTP source(s).                    |
    /// |   > 15  | Clients should not synchronise, unless explicitly configured to. |
    ///
    public var stratum: UInt8

    /// Minimum polling interval as a log2 value in seconds.
    ///
    /// In responses it is the server's value that the client is expected to adhere to, and is valid
    /// even when the stratum is 0. A value of 127 from a server is a polite request to not send any
    /// further requests. This is different in meaning from NTPv4, where it supersedes the
    /// Kiss-o'-Death RATE and DENY codes.
    public var poll: Int8

    /// Reported precision of the timestamps in the message as a rounded log2 value in seconds.
    public var precision: Int8

    /// Server's root delay.
    public var rootDelay: Time32

    /// Server's root dispersion.
    public var rootDispersion: Time32

    /// Timescale used for timestamps in the message.
    ///
    /// In requests it is the requested timescale; in responses it is the timescale of the receive
    /// and transmit timestamps.
    public var timescale: NTPv5Timescale

    /// NTP Era
    ///
    /// NTP timestamps have a maximum length of approximately 136 years, which means the first
    /// rollover into another era will occur in 2036.
    ///
    /// This corresponds to the receive timestamp.
    public var era: UInt8

    /// Flags set various indicators such as clients requested interleaved mode, the server
    /// confirming it is presently synchronised, or that a request from a client failed to
    /// authenticate.
    public var flags: NTPv5Flags

    /// A number generated by the server which enables interleaved mode.
    ///
    /// In requests it is set to 0, or a copy of the server cookie from the last received response.
    public var serverCookie: UInt64

    /// A random number generated by the client, returned by the server so the client can verify
    /// that the response is related to the request.
    public var clientCookie: UInt64

    /// Time when the server received a request.
    public var receiveTimestamp: Timestamp64

    /// Time when the server sent the response.
    public var transmitTimestamp: Timestamp64

    /// NTP Extensions that are sent/received on the wire.
    public var extensions: [NTPExtension]?

    /// NTP Extensions decrypted and authenticated from an NTS Authenticator Extension Field.
    ///
    /// Note that cryptography is not handled in this module.
    public var protectedExtensions: [NTPExtension]?

    /// Create a version 5 packet with every field specified.
    ///
    /// Prefer ``default`` and mutate when building a request.
    public init(
        leapIndicator: LeapIndicator,
        version: UInt8,
        mode: NTPv5Mode,
        stratum: UInt8,
        poll: Int8,
        precision: Int8,
        rootDelay: Time32,
        rootDispersion: Time32,
        timescale: NTPv5Timescale,
        era: UInt8,
        flags: NTPv5Flags,
        serverCookie: UInt64,
        clientCookie: UInt64,
        receiveTimestamp: Timestamp64,
        transmitTimestamp: Timestamp64,
        extensions: [NTPExtension]?,
        protectedExtensions: [NTPExtension]?
    ) {
        self.leapIndicator = leapIndicator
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
        self.protectedExtensions = protectedExtensions
    }
}

extension NTPv5Packet {
    // Most of these values are required for a request packet, assuming
    // UTC timescale and no interleaved mode.
    public static let `default` = NTPv5Packet(
        leapIndicator: .normal,
        version: 5,
        mode: .request,
        stratum: 0,
        poll: 0,
        precision: 0,
        rootDelay: Time32(0),
        rootDispersion: Time32(0),
        timescale: .UTC,
        era: 0,
        flags: NTPv5Flags([]),
        serverCookie: 0,
        clientCookie: 0,
        receiveTimestamp: Timestamp64(.zero),
        transmitTimestamp: Timestamp64(.zero),
        extensions: [],
        protectedExtensions: nil
    )
}
