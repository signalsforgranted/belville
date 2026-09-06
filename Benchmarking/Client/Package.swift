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
    name: "Wynne",
    dependencies: [
        .package(name: "belville", path: "../.."),
        .package(url: "https://github.com/apple/swift-log", from: "1.14.0"),
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.8.2"),
        .package(url: "https://github.com/apple/swift-configuration", from: "1.2.0", traits: [.defaults, "YAML"]),
        .package(url: "https://github.com/signalsforgranted/swift-nio-ssl/", branch: "export-keying-material"),

    ],
    targets: [
        .executableTarget(
            name: "wynne",
            dependencies: [
                .product(name: "NTPClient", package: "belville"),
                .product(name: "NTSClient", package: "belville"),
                .product(name: "Logging", package: "swift-log"),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "Configuration", package: "swift-configuration"),
                .product(name: "NIOSSL", package: "swift-nio-ssl"),
            ]
        )
    ]
)
