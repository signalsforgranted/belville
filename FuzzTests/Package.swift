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

// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "FuzzTesting",
    platforms: [
        .macOS(.v26)
    ],
    dependencies: [
        .package(name: "belville", path: ".."),
        .package(url: "https://github.com/apple/swift-nio", from: "2.101.0"),
    ],
    targets: [
        .target(
            name: "BelvilleFuzz",
            dependencies: [.product(name: "NIOCore", package: "swift-nio")]
        ),
        .executableTarget(
            name: "NTPFuzz",
            dependencies: [
                .target(name: "BelvilleFuzz"),
                .product(name: "NTP", package: "belville"),
                .product(name: "NIOCore", package: "swift-nio"),
            ]
        ),
        .executableTarget(
            name: "NTSFuzz",
            dependencies: [
                .target(name: "BelvilleFuzz"),
                .product(name: "NTS", package: "belville"),
                .product(name: "NIOCore", package: "swift-nio"),
            ]
        ),
    ]
)
