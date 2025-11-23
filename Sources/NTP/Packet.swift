/// These values are similar to NTPv4, however second addition and subtraction
/// are not explicitly on the calendar day of transmission but may occur at the
/// end of the current calendar month, being transmitted days or weeks before.
package struct NTPv5LeapIndicator: RawRepresentable, Sendable, Hashable {
    package var rawValue: UInt8
    package static let normal = Self(rawValue: 0)
    package static let addSecond = Self(rawValue: 1)
    package static let subtractSecond = Self(rawValue: 2)
    package static let unknown = Self(rawValue: 3)
    package init(rawValue: UInt8) {
        self.rawValue = rawValue
    }
}

/// Modes in reduced down to just unicast request and response.
package struct NTPv5Mode: RawRepresentable, Sendable, Hashable {
    package var rawValue: UInt8
    package static let request = Self(rawValue: 3)
    package static let response = Self(rawValue: 4)
    package init(rawValue: UInt8) {
        self.rawValue = rawValue
    }
}

/// NTPv5 introduces support for timescales other than UTC
/// As well as the explicit signalling of leap-smeared UTC, however it does not
/// signal the type of leap smaering (i.e. the smearing window).
package struct NTPv5Timescale: RawRepresentable, Sendable, Hashable {
    package var rawValue: UInt8
    package static let UTC = Self(rawValue: 0)
    package static let TAI = Self(rawValue: 1)
    package static let UT1 = Self(rawValue: 2)
    package static let leapSmearedUTC = Self(rawValue: 3)
    package init(rawValue: UInt8) {
        self.rawValue = rawValue
    }
}

/// Flags used by both clients and servers
package struct NTPv5Flags: Sendable, Hashable {
    package init(
        synchronized: Bool,
        interleaved: Bool,
        authenticationNak: Bool
    ) {
        self.synchronized = synchronized
        self.interleaved = interleaved
        self.authenticationNak = authenticationNak
    }

    package var synchronized: Bool
    package var interleaved: Bool
    package var authenticationNak: Bool
}

/// Extension field type mapping
/// Any values in the experimental range (0xF000-0xFFFF) are up for negotiation,
/// this is also used by current NTPv5 draft documents as well!
///
/// See also: https://www.iana.org/assignments/ntp-parameters/ntp-parameters.xhtml
package struct NTPv5ExtensionType: RawRepresentable, Sendable, Hashable {
    package var rawValue: UInt16

    package static let uniqueIdentifier = Self(rawValue: 0x104)
    package static let ntsCookie = Self(rawValue: 0x204)
    package static let ntsCookiePlaceholder = Self(rawValue: 0x304)
    package static let ntxEncryptedField = Self(rawValue: 0x404)

    // Experiment block, these will eventually be removed/renamed
    package static let padding = Self(rawValue: 0xF501)
    package static let mac = Self(rawValue: 0xf02)
    package static let referenceIdRequest = Self(rawValue: 0xF503)
    package static let referenceIdResponse = Self(rawValue: 0xF04)
    package static let serverInfo = Self(rawValue: 0xF05)
    package static let referenceTimestamp = Self(rawValue: 0xF07)
    package static let monotonicReceiveTimestamp = Self(rawValue: 0xf08)
    package static let draftIdentification = Self(rawValue: 0xF5FF)
    package init(rawValue: UInt16) {
        self.rawValue = rawValue
    }
}

package struct NTPv5Packet: Sendable, Hashable {
    package init(

        li: NTPv5LeapIndicator,
        version: UInt8,
        mode: NTPv5Mode,
        stratum: UInt8,
        poll: UInt8,
        precision: UInt8,
        rootDelay: UInt32,  // TODO: time32 support
        rootDispersion: UInt32,
        timescale: NTPv5Timescale,
        era: UInt8,
        flags: NTPv5Flags,
        serverCookie: UInt64,
        clientCookie: UInt64,
        receiveTimestamp: UInt64,  // TODO: Timestamp 64 support
        transmitTimestamp: UInt64,
        //extensions: [NTPv5Extension]?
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
        //self.extensions = extensions
    }
    package var li: NTPv5LeapIndicator
    package var version: UInt8
    package var mode: NTPv5Mode
    package var stratum: UInt8
    package var poll: UInt8
    package var precision: UInt8
    package var rootDelay: UInt32
    package var rootDispersion: UInt32
    package var timescale: NTPv5Timescale
    package var era: UInt8
    package var flags: NTPv5Flags
    package var serverCookie: UInt64
    package var clientCookie: UInt64
    package var receiveTimestamp: UInt64
    package var transmitTimestamp: UInt64
    //package var extensions: [NTPv5Extension]?
}

extension NTPv5Packet {
    package static let `default` = NTPv5Packet(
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
        flags: NTPv5Flags(
            synchronized: false,
            interleaved: false,
            authenticationNak: false
        ),
        serverCookie: 0,
        clientCookie: 0,
        receiveTimestamp: 0,
        transmitTimestamp: 0
            //extensions: []
    )
}
