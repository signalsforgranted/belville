import Configuration
import NIOSSL

public struct NTSServerConfiguration: Sendable {

    /// Network interface to listen to queries
    public let host: String

    /// TCP port
    public let port: Int

    /// The TLS ALPN identifier
    ///
    /// - SeeAlso:
    //  [IANA TLS Extension Registry] (https://www.iana.org/assignments/tls-extensiontype-values/tls-extensiontype-values.xhtml#alpn-protocol-ids)
    private let alpn: String

    /// TLS Configuration comprising of the certification chain and private key
    private let tlsConfig: TLSConfiguration

    /// Maximum threads to allocate
    public let maxThreads: Int = 1

    /// - Throws: If the TLS certificate configuration is not set or invalids
    public init(config: ConfigReader) throws {
        self.host = config.string(forKey: "host", default: "::")
        self.port = config.int(forKey: "port", default: 4460)
        self.alpn = config.string(forKey: "alpn", default: "ntske/1")

        let certChain = try config.requiredString(forKey: "cert_file")
        let priKey = try config.requiredString(forKey: "key_file")

        self.tlsConfig = TLSConfiguration.makeServerConfiguration(
            certificateChain: try NIOSSLCertificate.fromPEMFile(certChain).map { .certificate($0) },
            privateKey: try .privateKey(.init(file: priKey, format: .pem))
        )
    }

}
