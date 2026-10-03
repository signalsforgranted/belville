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

import NTP

/// Calculation of a one-way measurement
///
/// The source marks the passing of each second without a round trip to measure delay against. This
/// is used when measuring against a non-NTP source, for example PPS.
///
/// A pulse says where the second boundary is, not which specific second it is. The caller _must_
/// have the clock within under half a second from a two-way source before feeding measurements and
/// register the source with a period of a second so that the filter folds, and selection keeps it
/// out of the vote.
public enum OneWayMeasurement {

    /// Offset of the pulse from the second boundary it marks, give or take ±0.5 seconds.
    public static func offset(of pulse: Timestamp64) -> NTPDuration {
        let fraction = Int64(pulse.rawValue & 0xffff_ffff)
        return NTPDuration(fraction < 0x8000_0000 ? -fraction : 0x1_0000_0000 - fraction)
    }

    /// Calculate the offset of a time request
    ///
    /// - Note: We cannot carry accurate leap second or synchronised status as they are unknown,
    ///         they are hard-coded values.
    /// - Parameters:
    ///   - pulse: Timestamp when a PPS pulse was received
    ///   - correction: Cable delay correction in the PPS signal
    ///   - rootDispersion: Local reference's root dispersion
    ///   - precision: Local reference's reported precision
    /// - Returns: An `InternalMeasurement` wrapping the offsetand other parameters
    public static func compute(
        pulse: Timestamp64,
        correction: NTPDuration = .zero,
        rootDispersion: NTPDuration,
        precision: Int8
    ) -> InternalMeasurement<Void> {
        InternalMeasurement(
            delay: (),
            offset: offset(of: pulse) + correction,
            localtime: pulse,
            rootDelay: .zero,
            rootDispersion: rootDispersion,
            leap: .unknown,
            synchronised: true,
            precision: precision,
            stratum: 0
        )
    }

}

/// Calculation of the standard NTP two-way measurement
///
/// ```
///      Server         T2   T3
///         ────────────┼─────┼────────
///                    ╱       ╲
///           request ╱         ╲ response    → time
///                  ╱           ╲
///         ────────┼─────────────┼─────
///      Client     T1           T4
/// ```
public enum TwoWayMeasurement {

    /// Calculate the offset and delay of a time request
    ///
    /// - Parameters:
    ///   - origin: Time when client sent the packet (aka T1)
    ///   - receive: Time when server received the packet (T2)
    ///   - transmit: Time when server sent the response (T3)
    ///   - destination: Time response received by client (T4)
    ///   - rootDelay: Server's root delay
    ///   - rootDispersion: Server's root dispersion
    ///   - leap: Leap second indicator
    ///   - precision: Server's reported precision
    ///   - stratum: Server's stratum
    /// - Returns: An `InternalMeasurement` wrapping the offset, delay, and other parameters
    public static func compute(
        origin: Timestamp64,
        receive: Timestamp64,
        transmit: Timestamp64,
        destination: Timestamp64,
        roundTripDelay: NTPDuration,
        rootDelay: NTPDuration,
        rootDispersion: NTPDuration,
        leap: LeapIndicator,
        synchronised: Bool,
        precision: Int8,
        stratum: UInt8
    ) -> InternalMeasurement<NTPDuration> {
        let offset = ((receive - origin) + (transmit - destination)) / 2
        let processingTime = transmit - receive
        let delay = roundTripDelay - processingTime

        return InternalMeasurement(
            delay: delay,
            offset: offset,
            localtime: destination,
            rootDelay: rootDelay,
            rootDispersion: rootDispersion,
            leap: leap,
            synchronised: synchronised,
            precision: precision,
            stratum: stratum
        )
    }
}
