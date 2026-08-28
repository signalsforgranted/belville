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

// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "belville",
    platforms: [
        .macOS(.v26)
    ],
    products: [
        .library(name: "Clock", targets: ["Clock"]),
        .library(name: "ClockPlatform", targets: ["ClockPlatform"]),
        .library(name: "NTP", targets: ["NTP"]),
        .library(name: "NTPClient", targets: ["NTPClient"]),
        .library(name: "NTPServer", targets: ["NTPServer"]),
        .library(name: "NTS", targets: ["NTS"]),
        .library(name: "NTSClient", targets: ["NTSClient"]),
        .library(name: "NTSCrypto", targets: ["NTSCrypto"]),
        .library(name: "NTSServer", targets: ["NTSServer"]),
        .library(name: "Sync", targets: ["Sync"]),
        .executable(name: "arnold", targets: ["arnold"]),
        .executable(name: "belville", targets: ["belville"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-system", from: "1.6.0"),
        .package(url: "https://github.com/apple/swift-nio", from: "2.101.0"),
        .package(url: "https://github.com/swift-server/swift-service-lifecycle", from: "2.0.0"),

        .package(url: "https://github.com/apple/swift-async-dns-resolver", .upToNextMajor(from: "0.1.0")),

        // TODO: Revert once #595 is merged and new release made available
        .package(url: "https://github.com/signalsforgranted/swift-nio-ssl/", branch: "export-keying-material"),
        //.package(url: "https://github.com/apple/swift-nio-ssl", from: "2.37.0"),
        .package(url: "https://github.com/apple/swift-crypto.git", "1.0.0"..<"5.0.0"),

        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.8.2"),

        .package(url: "https://github.com/apple/swift-configuration", from: "1.2.0", traits: [.defaults, "YAML"]),
        .package(url: "https://github.com/jpsim/Yams", from: "6.2.2"),

        .package(url: "https://github.com/apple/swift-log", from: "1.14.0"),
        .package(url: "https://github.com/apple/swift-metrics", "1.0.0"..<"3.0.0"),

        // Test and development dependencies
        .package(url: "https://github.com/pointfreeco/swift-clocks", from: "1.1.0"),
        .package(url: "https://github.com/swiftlang/swift-docc-plugin", from: "1.5.0"),
    ],
    targets: [
        .target(
            name: "Clock",
            dependencies: [.target(name: "ClockPlatform")]
        ),
        .target(name: "ClockPlatform"),
        .target(
            name: "NTP",
            dependencies: [
                .target(name: "Clock"),
                .product(name: "NIOCore", package: "swift-nio"),
            ]
        ),
        .target(
            name: "NTPClient",
            dependencies: [
                .target(name: "Clock"),
                .target(name: "NTP"),
                .target(name: "Sync"),
                .target(name: "NTSClient"),
                .product(name: "NIOPosix", package: "swift-nio"),
                .product(name: "ServiceLifecycle", package: "swift-service-lifecycle"),
                .product(name: "AsyncDNSResolver", package: "swift-async-dns-resolver"),
                .product(name: "Configuration", package: "swift-configuration"),
                .product(name: "Logging", package: "swift-log"),
                .product(name: "Yams", package: "Yams"),
            ]
        ),
        .target(
            name: "NTPServer",
            dependencies: [
                .target(name: "Clock"),
                .target(name: "NTP"),
                .target(name: "NTS"),
                .target(name: "NTSCrypto"),
                .product(name: "NIOPosix", package: "swift-nio"),
                .product(name: "ServiceLifecycle", package: "swift-service-lifecycle"),
                .product(name: "Configuration", package: "swift-configuration"),
                .product(name: "Logging", package: "swift-log"),
            ]
        ),
        .target(
            name: "NTS",
            dependencies: [
                .target(name: "NTSCrypto"),
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOSSL", package: "swift-nio-ssl"),
            ]
        ),
        .target(
            name: "NTSClient",
            dependencies: [
                .target(name: "NTS"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOPosix", package: "swift-nio"),
                .product(name: "NIOTLS", package: "swift-nio"),
                .product(name: "NIOSSL", package: "swift-nio-ssl"),
                .product(name: "Configuration", package: "swift-configuration"),
                .product(name: "Logging", package: "swift-log"),
            ]
        ),
        .target(
            name: "NTSCrypto",
            dependencies: [
                .target(name: "NTP"),
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "CryptoExtras", package: "swift-crypto"),
            ]
        ),
        .target(
            name: "NTSServer",
            dependencies: [
                .target(name: "NTS"),
                .product(name: "NIOSSL", package: "swift-nio-ssl"),
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "ServiceLifecycle", package: "swift-service-lifecycle"),
                .product(name: "Configuration", package: "swift-configuration"),
                .product(name: "Logging", package: "swift-log"),
                .product(name: "Metrics", package: "swift-metrics"),
            ]
        ),
        .target(
            name: "Sync",
            dependencies: [
                .target(name: "NTP"),
                .product(name: "Configuration", package: "swift-configuration"),
                .product(name: "Logging", package: "swift-log"),
                .product(name: "Metrics", package: "swift-metrics"),
            ]
        ),
        .executableTarget(
            name: "arnold",
            dependencies: [
                .target(name: "NTPClient"),
                .target(name: "NTSClient"),
                .product(name: "Logging", package: "swift-log"),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "Configuration", package: "swift-configuration"),
                .product(name: "NIOSSL", package: "swift-nio-ssl"),
            ]
        ),
        .executableTarget(
            name: "belville",
            dependencies: [
                .target(name: "NTPClient"),
                .target(name: "NTPServer"),
                .target(name: "NTSServer"),
                .product(name: "Logging", package: "swift-log"),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "Configuration", package: "swift-configuration"),
            ]
        ),
        .testTarget(
            name: "ClockTests",
            dependencies: ["Clock"]
        ),
        .testTarget(
            name: "NTPTests",
            dependencies: [
                .target(name: "NTP"),
                .product(name: "SystemPackage", package: "swift-system"),
            ],
            resources: [
                .copy("Fixtures")
            ]
        ),
        .testTarget(
            name: "NTPClientTests",
            dependencies: [
                .target(name: "NTP"),
                .target(name: "NTPClient"),
                .target(name: "Sync"),
                .product(name: "NIOEmbedded", package: "swift-nio"),
                .product(name: "Clocks", package: "swift-clocks"),
            ]
        ),
        .testTarget(
            name: "NTPServerTests",
            dependencies: [
                .target(name: "NTP"),
                .target(name: "NTPClient"),
                .target(name: "NTPServer"),
                .target(name: "NTSClient"),
                .product(name: "NIOEmbedded", package: "swift-nio"),
            ]
        ),
        .testTarget(
            name: "NTSTests",
            dependencies: [
                .target(name: "NTS"),
                .product(name: "NIOEmbedded", package: "swift-nio"),
                .product(name: "NIOSSL", package: "swift-nio-ssl"),
            ]
        ),
        .testTarget(
            name: "NTSClientTests",
            dependencies: [
                .target(name: "NTS"),
                .target(name: "NTSClient"),
            ]
        ),
        .testTarget(
            name: "NTSCryptoTests",
            dependencies: ["NTSCrypto"]
        ),
        .testTarget(
            name: "NTSServerTests",
            dependencies: [
                .target(name: "NTS"),
                .target(name: "NTSServer"),
                .product(name: "NIOEmbedded", package: "swift-nio"),
            ]
        ),
        .testTarget(
            name: "SyncTests",
            dependencies: ["Sync"]
        ),
    ]
)
