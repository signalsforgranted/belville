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

/// Calculation of the standard NTP two-way measurement
///
/// ```
///      Server         T2   T3
///         ------------+----+--------
///                    /      \
///           request /        \ response       ---> time
///                  /          \
///         --------+------------+-----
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
        precision: Int8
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
            precision: precision
        )
    }
}
