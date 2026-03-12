import Configuration
import Logging
import NIOCore
import NIOEmbedded
import NIOSSL
import NTS
import Testing

@testable import NTSServer

@Test func handleRequest() throws {
    let configProvider = MutableInMemoryProvider(initialValues: [
        "host": "[::]",
        "port": 4460

    ])

    // This certificate and key pair were generated with the following:
    // ```
    // openssl req -x509 -newkey ed25519 -sha256 -days 3650 -nodes \
    //    -keyout private.pem -out cert.pem -subj '/CN=belville.example' \
    //    -extensions san \
    //    -config <(echo '[req]'; echo 'distinguished_name=req';
    //              echo '[san]'; echo 'subjectAltName=DNS:belville.example')
    // ```
    let serverCert = """
    -----BEGIN CERTIFICATE-----
    MIIBNTCB6KADAgECAhQ/p0x527DbaYiGRWARUivQVav/7jAFBgMrZXAwGzEZMBcG
    A1UEAwwQYmVsdmlsbGUuZXhhbXBsZTAeFw0yNjAzMTIwOTE0MDNaFw0zNjAzMDkw
    OTE0MDNaMBsxGTAXBgNVBAMMEGJlbHZpbGxlLmV4YW1wbGUwKjAFBgMrZXADIQAg
    23ZzyIQEVdwC4NqSNEO7psOExse6A1XDmpTipTPXAaM+MDwwGwYDVR0RBBQwEoIQ
    YmVsdmlsbGUuZXhhbXBsZTAdBgNVHQ4EFgQUw6+Z69adIA+eHjpJ197YIYu3XyAw
    BQYDK2VwA0EAQelf9QRAJqknFEHOczPT+N0MbgLOjiWBTDAx9I2u5ze6D0LpbiOG
    UrWMJpHb75t51vAlwDqhKLSranwr1+rjDA==
    -----END CERTIFICATE-----
    """.utf8
    let serverKey = """
    -----BEGIN PRIVATE KEY-----
    MC4CAQAwBQYDK2VwBCIEIFPM7PMMuPYgDfonIPZNIP29jSgnjo40XSehWUbO6Rng
    -----END PRIVATE KEY-----
    """.utf8

    let config = ConfigReader(provider: configProvider)
    let serverConfig = try NTSServerConfiguration(config: config)
    var tlsConfig = TLSConfiguration.makeServerConfiguration(
        certificateChain: [
            .certificate(NIOSSLCertificate(bytes: .init(serverCert), format: .pem))
        ],
        privateKey: NIOSSLPrivateKeySource)
    tlsConfig.minimumTLSVersion = .tlsv13
    tlsConfig.applicationProtocols = ["ntske/1"]
}
