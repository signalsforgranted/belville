import Clock

/// Leap second indicator
///
/// Indicate if there is a known leap second being introduced in the immediate
/// future, or not. These may be inserted at 23:59:59 at the end of any calendar
/// month, but historically have only occurred in June and December.
///
/// - Note: In 2022 CGPM voted for new limits to be set on leap second insertion,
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

/// Reference ID
///
/// Where a stratum 1 server is acquiring time from a non-NTP source such as
/// GPS or radio, these are sent as part of NTPv4 packets. In NTPv5, these are
/// used as part of the calculation of the reference ID used for checking
/// synchronisation loops.
///
/// - SeeAlso:
///     - [IANA NTP Parameters Registry](https://www.iana.org/assignments/ntp-parameters/ntp-parameters.xhtml)
public enum ReferenceID: String, Sendable {

    // Satellite based services

    /// Geosynchronous Orbit Environment Satellite
    case GOES
    /// Global Position System
    case GPS
    /// Galileo Positioning System
    case GAL

    // General synchronisation

    /// Generic pulse-per-second
    case PPS
    /// Inter-Range Instrumentation Group
    case IRIG

    // Radio services

    /// LF Radio WWVB Ft. Collins, CO 60 kHz
    case WWVB
    /// LF Radio DCF77 Mainflingen, DE 77.5 kHz
    case DCF
    /// LF Radio HBG Prangins, HB 75 kHz
    /// - Note: HBG ceased transmission on the 1st of January 2012.
    case HBG
    /// LF Radio MSF Anthorn, UK 60 kHz
    case MSF
    /// LF Radio JJY Fukushima, JP 40 kHz, Saga, JP 60 kHz
    case JJY
    /// MF Radio LORAN C station, 100 kHz
    case LORC
    /// MF Radio Allouis, FR 162 kHz
    case TDF
    /// HF Radio CHU Ottawa, Ontario
    case CHU
    /// HF Radio WWV Ft. Collins, CO
    case WWV
    /// HF Radio WWVH Kauai, HI
    case WWVH

    // Telephony services

    /// NIST telephone modem
    case NIST
    /// NIST telephone modem
    case ACTS
    /// USNO telephone modem
    case USNO
    /// European telephone modem
    case PTB

    // Other

    /// UTC(DFM)
    case DFM
}

/// Timestamp64 is an NTP type used for timestamping packet transmission and receiving
///
/// NTP era information isn't carried within this data structure as it's always handled separately.
///
/// ## Epochs
///
/// Several epochs are important for us when performing calculations between various timescales:
///
/// |        Date       |    Offset     |   Epoch   |
/// |-------------------|---------------|-----------|
/// | January 1st, 1900 |             0 | NTP Era 0 |
/// | January 1st, 1970 | 2,208,988,800 | UNIX      |
/// | January 1st, 1972 | 2,272,060,800 | UTC       |
///
public struct Timestamp64: Sendable, Hashable, Equatable {
    public let seconds: UInt32
    public let fraction: UInt32

    public init(seconds: UInt32, fraction: UInt32) {
        self.seconds = seconds
        self.fraction = fraction
    }

    public init(_ value: UInt64) {
        self.seconds = UInt32(value >> 32)
        self.fraction = UInt32(value & 0xffffff)
    }
}

extension Timestamp64 {

    /// The number of seconds between NTP epoch and UNIX epoch
    ///
    /// We calculate this by multiplying the number of seconds per day (86400)
    /// with the number of days per year by the number of years, and adding the
    /// number of years that are a leap year (17) as additional days, noting
    /// the year 1900 was **not** a leap year.
    public static let NTPUnixOffset: UInt32 = (70 * 365 + 17) * 86400

    /// Convert an NTP timestamp representing UTC to POSIX.
    ///
    /// - Returns: A TimeSpec struct
    public func fromNTPUTCtoUnix(from: NTPv5Timescale) -> Clock.TimeSpec {
        Clock.TimeSpec(tv_sec: Int(self.seconds - Timestamp64.NTPUnixOffset), tv_nsec: Int(self.fraction))
    }

    /// Concatenate the timestamp into the 64 bits for the wire
    public func toUInt64() -> UInt64 {
        (UInt64(self.seconds) << 32) | UInt64(self.fraction)
    }

    public static func == (left: Timestamp64, right: Timestamp64) -> Bool {
        left.seconds == right.seconds && left.fraction == right.fraction
    }

}

// MARK: - NTP Version 4

/// NTP version 4 Modes
///
public struct NTPv4Mode: RawRepresentable, Sendable, Hashable {
    public var rawValue: UInt8
    public static let symmetricActive = Self(rawValue: 1)
    public static let symmetricPassive = Self(rawValue: 2)
    public static let request = Self(rawValue: 3)
    public static let response = Self(rawValue: 4)
    public static let broadcast = Self(rawValue: 5)
    public static let control = Self(rawValue: 6)
    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }
}

/// Kiss'o'-Death Codes
///
/// - SeeAlso:
///     - [IANA NTP Parameters Registry](https://www.iana.org/assignments/ntp-parameters/ntp-parameters.xhtml)
public enum NTPv4KissOfDeathCode: String, Sendable {
    ///The association belongs to a unicast server
    case ACST
    /// Server authentication failed
    case AUTH
    /// Autokey sequence failed
    case AUTO
    /// The association belongs to a broadcast server
    case BCST
    /// Cryptographic authentication or identification failed
    case CRYP
    /// Access denied by remote server
    case DENY
    /// Lost peer in symmetric mode
    case DROP
    /// Access denied due to local policy
    case RSTR
    /// The association has not yet synchronized for the first time
    case INIT
    /// The association belongs to a dynamically discovered server
    case MCST
    /// No key found. Either the key was never installed or is not trusted
    case NKEY
    /// Network Time Security (NTS) negative-acknowledgment (NAK)
    case NTSN
    ///  Rate exceeded. The server has temporarily denied access because the client exceeded the rate threshold
    case RATE
    /// Alteration of association from a remote host running ntpdc.
    case RMOT
    /// A step change in system time has occurred, but the association has not yet resynchronized
    case STEP
}

public struct NTPv4Packet: Sendable, Hashable {
    public init(
        li: LeapIndicator,
        version: UInt8,
        mode: NTPv5Mode,
        stratum: UInt8,
        poll: Int8,
        precision: Int8,
        rootDelay: UInt32,  // TODO: time32 support
        rootDispersion: UInt32,
        referenceId: UInt32,  // TODO: Use the `ReferenceID` type, but also support IPv4 and 0 values
        referenceTimestamp: Timestamp64,
        originTimestamp: Timestamp64,
        receiveTimestamp: Timestamp64,
        transmitTimestamp: Timestamp64,
        // TODO: Autokey Ident and Digest?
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
        self.referenceId = referenceId
        self.referenceTimestamp = referenceTimestamp
        self.originTimestamp = originTimestamp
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
    public var referenceId: UInt32
    public var referenceTimestamp: Timestamp64
    public var originTimestamp: Timestamp64
    public var receiveTimestamp: Timestamp64
    public var transmitTimestamp: Timestamp64
    public var extensions: [NTPExtension]?
}

extension NTPv4Packet {
    public static let `default` = NTPv4Packet(
        li: .normal,
        version: 4,
        mode: .request,
        stratum: 15,
        poll: 0,
        precision: 0,
        rootDelay: 0,
        rootDispersion: 0,
        referenceId: 0,
        referenceTimestamp: Timestamp64(0),
        originTimestamp: Timestamp64(0),
        receiveTimestamp: Timestamp64(0),
        transmitTimestamp: Timestamp64(0),
        extensions: []
    )
}

// MARK: - NTP Version 5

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

    /// Initialise from a string value
    ///
    /// This is useful when a timescale is defined from configuration.
    public init(timescale: String) {
        switch timescale {
        case "UTC": self.rawValue = 0
        case "TAI": self.rawValue = 1
        case "UT1": self.rawValue = 2
        case "leapSmearedUTC": self.rawValue = 3
        default:
            self.rawValue = 0  // TODO: Throw here instead?
        }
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
        receiveTimestamp: Timestamp64,
        transmitTimestamp: Timestamp64,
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
    public var receiveTimestamp: Timestamp64
    public var transmitTimestamp: Timestamp64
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
        receiveTimestamp: Timestamp64(0),
        transmitTimestamp: Timestamp64(0),
        extensions: []
    )
}
