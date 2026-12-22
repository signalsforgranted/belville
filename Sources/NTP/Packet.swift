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

/// An NTP message.
///
/// This type coalesces common values shared across all supported versions, and separates out values
/// that are for a specific version.
public struct NTPPacket: Sendable, Equatable {

    /// Leap second indicator
    public var leapIndicator: LeapIndicator

    /// NTP version and the fields specific to that version.
    ///
    /// The first byte of an NTP message is made up of the leap indicator, the version, and mode.
    /// Those are then kept in three different places: the leap indicator above, the version as
    /// case value, and the mode deeper inside as version 5 dropped support for multicast and
    /// monitoring (aka "mode 6").
    public var version: NTPVersion

    /// Stratum of the server
    ///
    /// In requests this is always 0. Servers may set the following values:
    ///
    /// | Stratum | Value                                                            |
    /// |---------|------------------------------------------------------------------|
    /// |    0    | Server is not available for synchronisation.                     |
    /// |    1    | Server derives time from a non-NTP time source (e.g. GNSS)       |
    /// |   2-15  | Server derives time from other NTP source(s).                    |
    /// |   > 15  | Clients should not synchronise, unless explicitly configured to. |
    public var stratum: UInt8

    /// Minimum polling interval as a log2 value in seconds.
    ///
    /// In responses it is the server's value that the client is expected to adhere to, and is valid
    /// even when the stratum is 0. A value of 127 from a server is a polite request to not send any
    /// further requests. This is different in meaning from NTPv4, where it supersedes the
    /// Kiss-o'-Death RATE and DENY codes.
    public var poll: Int8

    /// Reported precision of the timestamps in the message.
    public var precision: Int8

    /// Time when the server received a request.
    public var receiveTimestamp: Timestamp64

    /// Time when the server sent the response.
    public var transmitTimestamp: Timestamp64

    /// NTP Extensions that are sent/received on the wire.
    public var extensions: [NTPExtension]?

    public init(
        leapIndicator: LeapIndicator,
        version: NTPVersion,
        stratum: UInt8,
        poll: Int8,
        precision: Int8,
        receiveTimestamp: Timestamp64,
        transmitTimestamp: Timestamp64,
        extensions: [NTPExtension]?
    ) {
        self.leapIndicator = leapIndicator
        self.version = version
        self.stratum = stratum
        self.poll = poll
        self.precision = precision
        self.receiveTimestamp = receiveTimestamp
        self.transmitTimestamp = transmitTimestamp
        self.extensions = extensions
    }

}

extension NTPPacket {

    /// NTP version number.
    public enum NTPVersion: Sendable, Equatable {
        case v4(NTPv4Fields)
        case v5(NTPv5Fields)
        public var wireValue: UInt8 {
            switch self {
            case .v4: 4
            case .v5: 5
            }
        }
    }

    /// Fields specific to NTP version 4 packets.
    public struct NTPv4Fields: Sendable, Equatable {

        /// Message mode.
        public var mode: NTPv4Mode

        /// Server's root delay.
        public var rootDelay: ShortTime

        /// Server's root dispersion.
        public var rootDispersion: ShortTime

        /// Reference ID
        ///
        /// Identifies where a server sources time from. On a stratum 1 server acquiring time from a
        /// non-NTP source this is usually either GNSS, PPS, or rarely a radio or telephony service.
        ///
        /// The value can also be:
        /// * A non-IANA registered ASCII text value
        /// * An IP version 4 address
        /// * A concatenated MD5 of an IP version 6 address
        /// * A "Kiss-o'-Death" code
        ///
        /// - SeeAlso:
        ///   - [IANA NTP Parameters Registry](https://www.iana.org/assignments/ntp-parameters/ntp-parameters.xhtml)
        public var referenceId: UInt32

        /// Time when the system clock was last set or corrected.
        ///
        /// This field is also used by clients and servers signaling to upgrade the connection to NTPv5.
        public var referenceTimestamp: Timestamp64

        /// Time when the client transmitted the request.
        public var originTimestamp: Timestamp64

        /// Clients wishing to signal an upgrade of an NTPv4 to NTPv5 connection use this value
        /// ("NTP5DRFT") in their reference timestamp, whilst NTPv5 is not yet published as RFC.
        public static let v5DraftUpgrade: Timestamp64 = Timestamp64(0x4E54_5035_4452_4654)

        /// Clients wishing to signal an upgrade of an NTPv4 to NTPv5 connection use this value
        /// ("NTP5NTP5") in their reference timestamp. This value should not be used until after the
        /// NTP version 5 specification is complete.
        static let v5Upgrade: Timestamp64 = Timestamp64(0x4E54_5035_4E54_5035)

        public init(
            mode: NTPv4Mode,
            rootDelay: ShortTime,
            rootDispersion: ShortTime,
            referenceId: UInt32,
            referenceTimestamp: Timestamp64,
            originTimestamp: Timestamp64
        ) {
            self.mode = mode
            self.rootDelay = rootDelay
            self.rootDispersion = rootDispersion
            self.referenceId = referenceId
            self.referenceTimestamp = referenceTimestamp
            self.originTimestamp = originTimestamp
        }
    }

    /// Fields specific to NTP version 5 packets.
    public struct NTPv5Fields: Sendable, Equatable {

        /// Message mode.
        public var mode: NTPv5Mode

        /// Server's root delay.
        public var rootDelay: Time32

        /// Server's root dispersion.
        public var rootDispersion: Time32

        /// Timescale used for timestamps in the message.
        ///
        /// In requests it is the requested timescale; in responses it is the timescale of the
        /// receive and transmit timestamps.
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

        public init(
            mode: NTPv5Mode,
            rootDelay: Time32,
            rootDispersion: Time32,
            timescale: NTPv5Timescale,
            era: UInt8,
            flags: NTPv5Flags,
            serverCookie: UInt64,
            clientCookie: UInt64
        ) {
            self.mode = mode
            self.rootDelay = rootDelay
            self.rootDispersion = rootDispersion
            self.timescale = timescale
            self.era = era
            self.flags = flags
            self.serverCookie = serverCookie
            self.clientCookie = clientCookie
        }
    }

    /// Return `true` if the message is a mode 3 (unicast request), otherwise `false`.
    public var isRequest: Bool {
        switch version {
        case .v4(let f): f.mode == .request
        case .v5(let f): f.mode == .request
        }
    }

    /// Return `true` if the message is mode 4 (unicast response), otherwise `false`.
    public var isResponse: Bool {
        switch version {
        case .v4(let f): f.mode == .response
        case .v5(let f): f.mode == .response
        }
    }

    /// The NTPv4 Kiss-o'-Death code if set, otherwise `nil`.
    public var kissCode: UInt32? {
        guard case .v4(let fields) = version, fields.mode == .response, stratum == 0 else { return nil }
        return fields.referenceId
    }

    /// Whether the server claims its clock is synchronised.
    public var isSynchronised: Bool {
        switch version {
        case .v4: leapIndicator.isSynchronised && (1...15).contains(stratum)
        case .v5(let fields): fields.flags.contains(.synchronized)
        }
    }

    /// Root Delay
    public var rootDelay: NTPDuration {
        switch version {
        case .v4(let fields): fields.rootDelay.toNTPDuration()
        case .v5(let fields): fields.rootDelay.toNTPDuration()
        }
    }

    /// Root Dispersion
    public var rootDispersion: NTPDuration {
        switch version {
        case .v4(let fields): fields.rootDispersion.toNTPDuration()
        case .v5(let fields): fields.rootDispersion.toNTPDuration()
        }
    }

    /// A default request
    /// - Parameters:
    ///   - clientCookie: Client Cookie
    /// - Returns: Request packet with UTC timescale
    public static func v5Request(clientCookie: UInt64 = 0) -> NTPPacket {
        NTPPacket(
            leapIndicator: .normal,
            version: .v5(
                NTPv5Fields(
                    mode: .request,
                    rootDelay: Time32(0),
                    rootDispersion: Time32(0),
                    timescale: .UTC,
                    era: 0,
                    flags: NTPv5Flags([]),
                    serverCookie: 0,
                    clientCookie: clientCookie
                )
            ),
            stratum: 0,
            poll: 0,
            precision: 0,
            receiveTimestamp: .zero,
            transmitTimestamp: .zero,
            extensions: []
        )
    }

    /// A version 5 request with a zero client cookie.
    public static let v5Request = Self.v5Request(clientCookie: 0)

    /// A version 4 request.
    public static let v4Request = NTPPacket(
        leapIndicator: .normal,
        version: .v4(
            NTPv4Fields(
                mode: .request,
                rootDelay: ShortTime(0),
                rootDispersion: ShortTime(0),
                referenceId: UInt32(0),
                referenceTimestamp: .zero,
                originTimestamp: .zero
            )
        ),
        stratum: 0,
        poll: 0,
        precision: 0,
        receiveTimestamp: .zero,
        transmitTimestamp: .zero,
        extensions: []
    )
}

/// Leap second indicator
///
/// Indicate if there is a known leap second being introduced in the immediate future, or not. These
/// may be inserted at 23:59:59 at the end of any calendar month, but historically have only
/// occurred in June and December.
///
/// - Note: At CGPM 2026, BIPM members agreed from 20 May 2027 to cease with leap second corrections
///         and to permit the difference between UT1 and UTC to be up to an hour, which means it
///         will likely be several centuries before we will consider and timescale adjustments.
/// - SeeAlso: https://doi.org/10.59161/CGPM2026RES5E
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
    /// True for all values except ``unknown``, which the server sends when it has no time source.
    public var isSynchronised: Bool { self != .unknown }
}

// MARK: - NTP Version 4

/// NTP version 4 modes
public struct NTPv4Mode: RawRepresentable, Sendable, Equatable {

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

    public init(rawValue: UInt8) { self.rawValue = rawValue }
}

// MARK: - NTP Version 5

/// Modes
///
/// Modes in version 5 are reduced down to just unicast request and response, as others present in
/// version 4 (in particular mode 6) are associated with various vulnerabilities.
public enum NTPv5Mode: UInt8, Sendable, Equatable {

    /// Request from a client.
    case request = 3

    /// Response from a server.
    case response = 4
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

    public init(rawValue: UInt8) { self.rawValue = rawValue }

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

    /// Synchronised - set by server when the server's clock is synchronised.
    public static let synchronized = NTPv5Flags(rawValue: 0x1)

    /// Interleaved - Used by clients to negotiate and servers to confirm that interleaved mode is in use.
    public static let interleaved = NTPv5Flags(rawValue: 0x2)

    /// Authentication NAK - Used by servers to signify that authentication of the request has failed.
    public static let authenticationNak = NTPv5Flags(rawValue: 0x4)

    public init(rawValue: UInt16) { self.rawValue = rawValue }
}
