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

#if os(Linux)

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

import ClockPlatform

/// `pps_fdata` type
typealias PPSFetchData = pps_fdata

extension PPSFetchData {

    /// A request for the last pulse captured
    ///
    /// Value of zero asks the kernel to report immediately, so it does not block.
    static var lastCaptured: PPSFetchData {
        var data = PPSFetchData()
        data.timeout.sec = 0
        data.timeout.nsec = 0
        data.timeout.flags = 0
        return data
    }
}

/// `pps_kparams` type
typealias PPSParameters = pps_kparams

extension PPSParameters {

    /// Version of the kernel's interface
    static var apiVersion: Int32 { PPS_API_VERS_1 }

    /// The timestamp format the source is going to capture
    var captureMode: PPSCapabilities {
        get { PPSCapabilities(rawValue: mode) }
        set { mode = newValue.rawValue }
    }
}

/// Implementation for Linux using the kernel's included PPS interface.
public final class PPSCharacterDevice: PPSSource {

    private let descriptor: Int32

    public init(path: String) throws {
        let descriptor = unsafe open(path, O_RDONLY)
        guard descriptor >= 0 else {
            throw PPSErrors.DeviceOpenError(errno: errno)
        }
        self.descriptor = descriptor
        try captureLeadingEdges()
    }

    deinit {
        close(self.descriptor)
    }

    /// Check the supported capabilities of the PPS source
    ///
    /// - Throws: If the underlying system call fails
    /// - Returns: The `OptionSet` of potential capabilities supported
    public func capabilities() throws -> PPSCapabilities {
        var capabilities: Int32 = 0
        guard unsafe belville_pps_getcap(self.descriptor, &capabilities) == 0 else {
            throw PPSErrors.CapabilitiesReadError(errno: errno)
        }
        return PPSCapabilities(rawValue: capabilities)
    }

    /// Fetch a pulse
    ///
    /// - Throws: If the underlying system call fails
    /// - Returns: Time of a given PPS pulse, and sequence
    public func fetch() throws -> PPSPulse? {
        var data = PPSFetchData.lastCaptured
        guard unsafe belville_pps_fetch(self.descriptor, &data) == 0 else {
            throw PPSErrors.FetchError(errno: errno)
        }
        guard data.info.assert_sequence > 0 else {
            return nil
        }
        return PPSPulse(
            sequence: data.info.assert_sequence,
            time: Clock.TimeSpec(
                tv_sec: Int(data.info.assert_tu.sec),
                tv_nsec: Int(data.info.assert_tu.nsec)
            )
        )
    }

    private func captureLeadingEdges() throws {
        guard try capabilities().contains(.captureAssert) else {
            throw PPSErrors.AssertCaptureUnsupported()
        }
        var params = PPSParameters()
        guard unsafe belville_pps_getparams(self.descriptor, &params) == 0 else {
            throw PPSErrors.ParameterReadError(errno: errno)
        }
        guard !params.captureMode.contains(.captureAssert) else {
            return
        }
        params.api_version = PPSParameters.apiVersion
        params.captureMode.insert(.captureAssert)
        guard unsafe belville_pps_setparams(self.descriptor, &params) == 0 else {
            throw PPSErrors.ParameterUpdateError(errno: errno)
        }
    }

}

#endif  // os(Linux)
