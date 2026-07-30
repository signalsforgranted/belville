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

public struct NTPClientProcessor: Sendable {

    let config: NTPClientConfiguration

    public init(config: NTPClientConfiguration) {
        self.config = config
    }
}

extension NTPClientProcessor {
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
}
