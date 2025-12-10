import NTP

struct NTPServerProcessor: Sendable {
    let config: NTPServerConfiguration
}

extension NTPServerProcessor {
    ///
    func handleRequest(_ req: NTPv5Packet) -> NTPv5Packet {
        // TODO: Check the version against supported
        // TODO: Do we sanity check values? In requests, most fields are zero.
        // TODO: Check extensions - including NTS?!
    }
}
