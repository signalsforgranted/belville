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
