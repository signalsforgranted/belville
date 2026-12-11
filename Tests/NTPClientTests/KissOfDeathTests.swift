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
import Testing

@testable import NTPClient

struct KissOfDeathTests {

    func response(_ request: NTPPacket, stratum: UInt8, poll: Int8 = 6, refid: String? = nil) -> NTPPacket {
        var packet = request
        packet.stratum = stratum
        packet.poll = poll
        switch packet.version {
        case .v4(var fields):
            fields.mode = .response
            fields.referenceId = refid.flatMap(ReferenceId.encode) ?? 0
            packet.version = .v4(fields)
        case .v5(var fields):
            fields.mode = .response
            packet.version = .v5(fields)
        }
        return packet
    }
    @Test(
        "NTPv4 kiss codes",
        arguments: [
            ("DENY", KissOfDeath.stop), ("RSTR", .stop), ("RATE", .backoff), ("INIT", .discard),
        ]
    )
    func v4KissCodes(code: String, expected: KissOfDeath) {
        #expect(KissOfDeath.classify(response(.v4Request, stratum: 0, refid: code)) == expected)
    }

    @Test(
        "NTPv5 poll and stratum signals",
        arguments: [
            (2, 127, KissOfDeath.stop), (0, 127, .stop), (0, 6, .discard), (2, 6, .none),
        ] as [(UInt8, Int8, KissOfDeath)]
    )
    func v5Signals(stratum: UInt8, poll: Int8, expected: KissOfDeath) {
        #expect(KissOfDeath.classify(response(.v5Request, stratum: stratum, poll: poll)) == expected)
    }

}
