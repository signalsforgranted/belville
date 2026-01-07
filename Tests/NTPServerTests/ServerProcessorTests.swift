import NTP
import Testing

@testable import NTPServer

func configBoilerplate() -> NTPServerConfiguration {
    NTPServerConfiguration(
        host: "[::]",
        port: 123,
        supportedVersion: 5,
        supportedTimescale: .UTC,
        pollingInterval: 64
    )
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

@Test func testRequestChecks() {
    let req = NTPv5Packet.default
    let processor = NTPServerProcessor(config: configBoilerplate())
    let tests: [NTPv5Packet] = [
        with(req) { $0.version = 4 },
        with(req) { $0.mode = .response },
        with(req) { $0.timescale = .TAI },
    ]

    for t in tests {
        #expect(processor.handleRequest(t) == nil)
    }

}

@Test func timestampsSet() {
    let req = NTPv5Packet.default
    let processor = NTPServerProcessor(config: configBoilerplate())
    let res = processor.handleRequest(req)
    #expect(res != nil)
    #expect(res!.receiveTimestamp > 0)
    #expect(res!.transmitTimestamp > 0)
    #expect(res!.poll == 64)
}
