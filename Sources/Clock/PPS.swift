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

#if os(macOS)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#else
#error("Unsupported platform!")
#endif

/// A source of pulse-per-second (PPS) events.
public protocol PPSSource: Sendable {
    func capabilities() throws -> PPSCapabilities
    func fetch() throws -> PPSPulse?
}

/// A single captured PPS pulse.
public struct PPSPulse: Sendable, Equatable {

    /// Counted pulses captured since source registration, starting at 1.
    public var sequence: UInt32

    /// Time the pulse arrived.
    public var time: Clock.TimeSpec

    /// Create a pulse
    public init(sequence: UInt32, time: Clock.TimeSpec) {
        self.sequence = sequence
        self.time = time
    }

    public static func == (left: PPSPulse, right: PPSPulse) -> Bool {
        left.sequence == right.sequence
            && left.time.tv_sec == right.time.tv_sec
            && left.time.tv_nsec == right.time.tv_nsec
    }

}

/// What a PPS source can and has been configured to do.
///
/// The raw values are the kernel's `PPS_*` bits explicitly written here rather than imported.
/// Unlike the `ioctl` request nubers, these are just constants set by the interface and not macros
/// which could vary between architectures.
public struct PPSCapabilities: OptionSet, Sendable {
    public let rawValue: Int32
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// Timestamp the leading edge of each pulse (`PPS_CAPTUREASSERT`)
    public static let captureAssert = PPSCapabilities(rawValue: 0x01)

    /// Timestamp the trailing edge of each pulse (`PPS_CAPTURECLEAR`)
    public static let captureClear = PPSCapabilities(rawValue: 0x02)

    /// Timestamp leading and trailing edge pulses (`PPS_CAPTUREBOTH`)
    ///
    /// This value is the union of both assert and clear, so a source only contains it when it does
    /// both.
    public static let captureBoth = PPSCapabilities(rawValue: 0x03)

    /// Apply a correction to leading edge timestamps (`PPS_OFFSETASSERT`)
    public static let offsetAssert = PPSCapabilities(rawValue: 0x10)

    /// Apply a correction to trailing edge timestamps (`PPS_OFFSETCLEAR`)
    public static let offsetClear = PPSCapabilities(rawValue: 0x20)

    /// Echo each leading edge back out of the source (`PPS_ECHOASSERT`)
    public static let echoAssert = PPSCapabilities(rawValue: 0x40)

    /// Echo each trailing edge back out of the source (`PPS_ECHOCLEAR`)
    public static let echoClear = PPSCapabilities(rawValue: 0x80)

    /// Wait for the next pulse, rather than only reporting the last one (`PPS_CANWAIT`)
    public static let canWait = PPSCapabilities(rawValue: 0x100)

    /// Reserved by the kernel for `poll(2)` support, "reserved for future use" (`PPS_CANPOLL`)
    public static let canPoll = PPSCapabilities(rawValue: 0x200)

    /// Report timestamps as a ``Clock.TimeSpec`` (`PPS_TSFMT_TSPEC`)
    public static let timestampTimeSpec = PPSCapabilities(rawValue: 0x1000)

    /// Report timestamps in NTP's own format (`PPS_TSFMT_NTPFP`)
    public static let timestampNTP = PPSCapabilities(rawValue: 0x2000)
}

public protocol PPSError: Error {}

public enum PPSErrors: Sendable {

    /// Device could not be accessed
    public struct DeviceOpenError: PPSError { public let errno: Int32 }

    /// Unable to read the capabilities
    public struct CapabilitiesReadError: PPSError { public let errno: Int32 }

    /// Attempted to read a parameter failed
    public struct ParameterReadError: PPSError { public let errno: Int32 }

    /// Updating a parameter failed
    public struct ParameterUpdateError: PPSError { public let errno: Int32 }

    /// Fetching a pulse failed
    public struct FetchError: PPSError { public let errno: Int32 }

    /// Unable to catch leading edge of the pulse
    public struct AssertCaptureUnsupported: PPSError {}
}
