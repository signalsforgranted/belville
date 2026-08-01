//============================================================================//
// This source file is part of the Belville project.
//
// Copyright 2025- the Belville authors.
// Licensed under Apache License v2.0.
//
// See LICENSE.txt for license information.
//
// SPDX-License-Identifier: Apache-2.0
//============================================================================//

import NTP
import Sync

/// Handle resoling upstream server host names, sending of requests, and computating time.
///
/// Like other processors, no direct network interactions happen here to separate actions on the wire
/// with logic.
public struct NTPClientProcessor: Sendable {

    let config: NTPClientConfiguration

    /// NTP version 5 introduces a padding extension type - this is done to make request packet sizes at least
    /// match response sizes, which acts as a mitigation towards certain types of DDoS attacks.
    public let defaultPadding: Int = 160

    /// The specific draft version of NTP version 5 we support
    // TODO: Conform to draft -09
    public let supportedV5Draft: String = "draft-ietf-ntp-ntpv5-07"

    public init(config: NTPClientConfiguration) {
        self.config = config
    }
}

extension NTPClientProcessor {

    /// Collect all values needed for internal measurement
    /// - Parameter res: Response from an NTP server
    /// - Returns:
    func internalMeasurement(_ res: NTPClientResponse) -> InternalMeasurement<NTPDuration> {
        TwoWayMeasurement.compute(
            origin: Timestamp64.fromTimeSpecToTimestamp64(res.txTimestamp),
            receive: res.data.receiveTimestamp,
            transmit: res.data.transmitTimestamp,
            destination: Timestamp64.fromTimeSpecToTimestamp64((res.rxTimestamp)),
            roundTripDelay: res.roundTripDelay,
            rootDelay: res.data.rootDelay.toNTPDuration(),
            rootDispersion: res.data.rootDispersion.toNTPDuration(),
            leap: res.data.leapIndicator,
            precision: res.data.precision
        )
    }

    /// Construct an version 5 request.
    ///
    /// - Parameter clientCookie: A random value for the client cookie
    /// - Returns:
    public func buildV5Request(clientCookie: UInt64) -> NTPv5Packet {
        var request = NTPv5Packet.default
        request.extensions = setupV5Extensions()
        request.clientCookie = clientCookie
        return request
    }

    /// For clients most of values we declare in extensions are fixed values, usually 0.
    /// So to save recomputation on every single request, pre-define them.
    ///
    /// - Returns: a list with extensions
    private func setupV5Extensions() -> [NTPExtension] {
        // TODO: ensure what we support here is in-line with latest draft and interop (#4)
        [
            NTPExtension.padding(self.defaultPadding),
            NTPExtension.serverInformation(NTPv5ServerInformation(rawValue: 0)),
            NTPExtension.draftIdentification(self.supportedV5Draft),
        ]
    }
}
