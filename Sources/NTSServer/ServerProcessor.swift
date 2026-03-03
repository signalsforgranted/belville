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
    /// - Parameters:
    ///     - req: The incoming NTS request
    /// - Returns: A response
    public func handleRequest(_ req: [NTSRecord]) -> [NTSRecord] {
        // TODO: Break this down. We shdould check:
        // * Things are in order
        var response: [NTSRecord] = []

        response.append(.endOfMessage)
        return response
    }
}
