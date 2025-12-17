import NTP

/// Do all the protocol logic in handling a request
///
/// This behaviour is set by a combination of protocol specification and of configuration.
public struct NTPServerProcessor: Sendable {
    let config: NTPServerConfiguration

    public init(config: NTPServerConfiguration) {
        self.config = config
    }
}

extension NTPServerProcessor {

    /// Process an incoming NTP packet based on the set configuration
    /// - Parameters:
    ///     - req: The incoming NTP packet
    /// - Returns: An ``NTPv5Packet`` on success, or ``nil`` if a check failed
    // TODO: Telemetry on failure types here?
    public func handleRequest(_ req: NTPv5Packet) -> NTPv5Packet? {
        // First match the version
        if req.version != self.config.supportedVersion { return nil }
        // Drop anything that is not a request
        if req.mode != .request { return nil }
        // Then timescale
        if req.timescale != self.config.supportedTimescale { return nil }

        // TODO: Do we sanity check values? In requests, most fields are zero.
        // Build up the basic components of the response
        var res = NTPv5Packet.default
        res.clientCookie = req.clientCookie
        res.stratum = config.stratum

        // TODO: Check extensions

        // TODO: Transmit timestamp
        // However, this is not as simple as just as setting it here, rather in a more ideal setup
        // the transmit timestamp would be set as late as possible, just before handing over to
        // whichever

        // res.receiveTimestamp =

        res.li = .unknown
        return res
    }
}
