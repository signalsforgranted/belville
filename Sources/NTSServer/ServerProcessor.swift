import NTS

///
public struct NTSServerProcessor: Sendable {
    let config: NTSServerConfiguration

    public init(config: NTSServerConfiguration) {
        self.config = config

    }
}

extension NTSServerProcessor {

    /// Process an incoming NTS request
    public func handleRequest(_ req: [NTSRecord]) -> [NTSRecord] {

    }
}
