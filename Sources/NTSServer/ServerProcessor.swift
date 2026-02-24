import NTS

public struct NTSServerProcessor: Sendable {
    let config: NTSServerConfiguration

    public init(config: NTSServerConfiguration) {
        self.config = config

    }
}