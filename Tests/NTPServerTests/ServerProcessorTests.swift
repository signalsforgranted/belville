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

import Configuration
import NTP
import Testing

@testable import NTPServer

struct NTPServerProcessorTests {
    static let knownReferenceId: [UInt8] = [
        0xa7, 0xea, 0xf9, 0x4f, 0xa7, 0xaa, 0xda, 0x34,
        0x33, 0x9c, 0xf8, 0x31, 0x7f, 0x36, 0x24,
    ]

    func boilerPlateConfiguration(
        localStratum: Bool = false,
        stratum: Int = 1,
        versions: [Int] = [4, 5],
        timescale: String = "UTC"
    ) throws -> NTPServerConfiguration {
        let provider = MutableInMemoryProvider(initialValues: [
            "ntp_server.host": "localhost",
            "ntp_server.port": 123,
            "ntp_server.stratum": ConfigValue(.int(stratum), isSecret: false),
            "ntp_server.supported_versions": ConfigValue(.intArray(versions), isSecret: false),
            "ntp_server.supported_timescale": ConfigValue(.string(timescale), isSecret: false),
            "ntp_server.local_stratum": ConfigValue(.bool(localStratum), isSecret: false),
        ])
        let config = ConfigReader(provider: provider)
        return try NTPServerConfiguration(config: config)
    }

    // Stub remove need to impact the local system clock
    struct UpstreamStub: UpstreamSyncSource {
        let leap: LeapIndicator
        var dispersion: NTPDuration = .zero
        var referenceTimestamp: Timestamp64 = .zero
        var stratum: UInt8? = nil
        var referenceId: UInt32? = nil
        func snapshot(at time: Timestamp64) async -> UpstreamSnapshot {
            (
                rootDelay: .zero,
                rootDispersion: dispersion,
                leapIndicator: leap,
                referenceTimestamp: referenceTimestamp,
                stratum: stratum,
                referenceId: referenceId
            )
        }
    }

    // This useful function allows us to duplicate a variable and set some things in one shot.
    // Kind of useful in testing, but maybe should be avoided in actual running code since we
    // can afford the performance cost here.
    // - SeeAlso: https://forums.swift.org/t/33134/7
    func with<T>(_ t: T, _ body: (inout T) throws -> Void) rethrows -> T {
        var t = t
        try body(&t)
        return t
    }

    /// Copy a version 5 packet, changing some of its version-specific fields.
    func withV5(_ packet: NTPPacket, _ body: (inout NTPPacket.NTPv5Fields) -> Void) -> NTPPacket {
        guard case .v5(var fields) = packet.version else { return packet }
        body(&fields)
        var packet = packet
        packet.version = .v5(fields)
        return packet
    }

    @Test("requests for unsupported features/versions are ignored")
    func testNTPRequestChecks() async throws {
        let req = NTPPacket.v5Request
        let processor = try NTPServerProcessor(config: boilerPlateConfiguration(), bloomFilter: BloomFilter())
        let tests: [NTPPacket] = [
            withV5(req) { $0.mode = .response },
            withV5(req) { $0.timescale = .TAI },
        ]

        for t in tests {
            #expect(await processor.handleRequest(t) == nil)
        }
    }

    @Test("the NTP server processor does set time fields correctly")
    func timestampsSet() async throws {
        let req = NTPPacket.v5Request
        let processor = try NTPServerProcessor(config: boilerPlateConfiguration(), bloomFilter: BloomFilter())
        let res = await processor.handleRequest(req)
        #expect(res != nil)
        #expect(res!.receiveTimestamp > .zero)
        #expect(res!.transmitTimestamp > .zero)
        #expect(res!.poll == 6)
    }

    @Test("Synchronisation flag tracks usable timestamps, not leap knowledge")
    func synchronisationFlagSet() async throws {
        let config = try boilerPlateConfiguration()
        let req = NTPPacket.v5Request

        let synced = NTPServerProcessor(
            config: config,
            upstreamSource: UpstreamStub(leap: .normal, stratum: 2),
            bloomFilter: BloomFilter()
        )
        let syncRes = await synced.handleRequest(req)
        #expect(syncRes!.isSynchronised)
        #expect(syncRes!.leapIndicator == .normal)

        // A source that cannot tell us about leap seconds such as GPS can still provide usable
        // timestamps, so it is synchronised with an unknown leap status.
        let leapUnaware = NTPServerProcessor(
            config: config,
            upstreamSource: UpstreamStub(leap: .unknown, stratum: 2),
            bloomFilter: BloomFilter()
        )
        let leapUnawareRes = await leapUnaware.handleRequest(req)
        #expect(leapUnawareRes!.isSynchronised)
        #expect(leapUnawareRes!.leapIndicator == .unknown)

        let standalone = NTPServerProcessor(config: config, bloomFilter: BloomFilter())
        let standaloneRes = await standalone.handleRequest(req)
        #expect(!standaloneRes!.isSynchronised)
        #expect(standaloneRes!.leapIndicator == .unknown)
    }

    @Test("Synchronisation status is not announced whilst dispersion is out of bound")
    func highDispersionImpactsSynchronisation() async throws {
        let config = try boilerPlateConfiguration()
        let v5req = NTPPacket.v5Request
        let vague = NTPServerProcessor(
            config: config,
            upstreamSource: UpstreamStub(leap: .normal, dispersion: NTPDuration(seconds: 12.0)),
            bloomFilter: BloomFilter()
        )
        let v5res = await vague.handleRequest(v5req)
        #expect(!v5res!.isSynchronised)
        #expect(v5res!.leapIndicator == .normal)
        #expect(v5res!.rootDispersion > NTPDuration(seconds: 1.0))

        let v4req = NTPPacket.v4Request
        let v4res = await vague.handleRequest(v4req)
        #expect(v4res!.leapIndicator == .unknown)
        #expect(!v4res!.isSynchronised)
    }

    @Test("Responses report a measured clock precision rather than the one second default")
    func precisionIsMeasured() async throws {
        let config = try boilerPlateConfiguration()
        let res = await NTPServerProcessor(config: config, bloomFilter: BloomFilter()).handleRequest(
            NTPPacket.v5Request
        )
        // Assuming a real clock does better than millisecond resolution,
        // a plain 0 means we never set it.
        #expect(res!.precision < -10)
    }

    @Test("Reference ID requests are answered with the matching slice of the filter")
    func referenceIdRequestAnswered() async throws {
        let config = try boilerPlateConfiguration()
        var filter = BloomFilter()
        try filter.add(Self.knownReferenceId)
        let processor = NTPServerProcessor(config: config, bloomFilter: filter)

        func respond(offset: UInt16, length: Int) async -> [UInt8]? {
            var req = NTPPacket.v5Request
            req.extensions = [.referenceIdRequest(offset, length: length)]
            for ext in await processor.handleRequest(req)?.extensions ?? [] {
                if case .referenceIdResponse(let chunk) = ext { return chunk }
            }
            return nil
        }

        var reassembled: [UInt8] = []
        for fragment in 0..<4 {
            let chunk = await respond(offset: UInt16(fragment * 128), length: 128)
            #expect(chunk?.count == 128, "The response must be the length that was requested")
            reassembled += chunk ?? []
        }
        #expect(reassembled == filter.chunk(offset: 0, length: 512))
        #expect(reassembled.contains { $0 != 0 }, "The reassembled filter carries our reference ID")
        #expect(await respond(offset: 385, length: 128) == nil)
    }

    @Test("Reference timestamp is taken from the upstream snapshot")
    func referenceTimestampFromUpstream() async throws {
        let reference = Timestamp64(UInt64(3_975_083_317) << 32)
        let sync = await NTPServerProcessor.synchronisation(
            config: try boilerPlateConfiguration(),
            upstream: UpstreamStub(
                leap: .normal,
                referenceTimestamp: reference,
                stratum: 2,
                referenceId: ReferenceId.encode("XBEL")
            ),
            at: reference + NTPDuration(seconds: 10)
        )
        #expect(sync.referenceTimestamp == reference)
        #expect(sync.stratum == 2)
        #expect(sync.referenceId == ReferenceId.encode("XBEL"))
    }

    @Test("Local stratum reports the request's receive time as the reference timestamp")
    func referenceTimestampLocalStratum() async throws {
        let at = Timestamp64(UInt64(3_975_083_317) << 32)
        let sync = await NTPServerProcessor.synchronisation(
            config: try boilerPlateConfiguration(localStratum: true),
            upstream: nil,
            at: at
        )
        #expect(sync.referenceTimestamp == at)
        #expect(sync.stratum == 1)
        #expect(sync.referenceId == ReferenceId.encode("LOCL"))
    }

    @Test("Without upstream or local stratum, the reference timestamp is zero")
    func referenceTimestampUnsynchronised() async throws {
        let sync = await NTPServerProcessor.synchronisation(
            config: try boilerPlateConfiguration(),
            upstream: nil,
            at: Timestamp64(UInt64(3_975_083_317) << 32)
        )
        #expect(sync.referenceTimestamp == .zero)
        #expect(sync.stratum == 0)
        #expect(sync.referenceId == 0)
    }

    @Test("A server not yet ready isn't synchronised")
    func serverIsUnsynchronised() async throws {
        let sync = await NTPServerProcessor.synchronisation(
            config: try boilerPlateConfiguration(),
            upstream: UpstreamStub(leap: .unknown, dispersion: .zero, stratum: nil),
            at: Timestamp64(UInt64(3_975_083_317) << 32)
        )
        #expect(!sync.synchronised)
        #expect(sync.stratum == 0)
        #expect(sync.referenceId == 0)
    }

    @Test("Local stratum reports as unsynchronised when stratum is 16")
    func unsynchronisedLocalStratum() async throws {
        let at = Timestamp64(UInt64(3_975_083_317) << 32)
        let sync = await NTPServerProcessor.synchronisation(
            config: try boilerPlateConfiguration(localStratum: true, stratum: 16),
            upstream: nil,
            at: at
        )
        #expect(!sync.synchronised)
        #expect(sync.stratum == 16)
        #expect(sync.referenceId == ReferenceId.encode("LOCL"))
    }

    @Test("NTPv4 leap indicator only signals unsynchronised when we are")
    func v4LeapIndicator() async throws {
        let config = try boilerPlateConfiguration()
        let req = NTPPacket.v4Request

        let leapUnaware = NTPServerProcessor(
            config: config,
            upstreamSource: UpstreamStub(leap: .unknown, stratum: 2),
            bloomFilter: BloomFilter()
        )
        let unAwareRes = try #require(await leapUnaware.handleRequest(req))
        #expect(unAwareRes.leapIndicator == .normal)
        #expect(unAwareRes.isSynchronised)

        let noUpstream = NTPServerProcessor(
            config: config,
            upstreamSource: nil,
            bloomFilter: BloomFilter()
        )
        let noUpstreamRes = try #require(await noUpstream.handleRequest(req))
        #expect(noUpstreamRes.leapIndicator == .unknown)
        #expect(noUpstreamRes.stratum == 0)
    }

    @Test("Response matches what the client sent")
    func originEcho() async throws {
        let config = try boilerPlateConfiguration()
        let noUpstream = NTPServerProcessor(
            config: config,
            upstreamSource: nil,
            bloomFilter: BloomFilter()
        )
        let stamp = Timestamp64(0x1234_5678_9abc_def0)
        let req = with(NTPPacket.v4Request) { $0.transmitTimestamp = stamp }
        let res = try #require(await noUpstream.handleRequest(req))
        guard case .v4(let fields) = res.version else {
            Issue.record("Not an NTPv4 response")
            return
        }
        #expect(fields.originTimestamp == stamp)
        #expect(fields.mode == .response)
        #expect(res.receiveTimestamp > .zero)
        #expect(res.extensions == nil)
    }

}
