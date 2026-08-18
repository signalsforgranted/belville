//============================================================================//
// This source file is part of the Belville project.
//
// Copyright 2025- the Belville authors.
// Licensed under Apache License v2.0.
//
// See LICENSE.txt for license information.
//
// SPDX-License-Identifier: Apache-2.0
//============================================================================//

// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "FuzzTesting",
    dependencies: [
        .package(name: "belville", path: ".."),
        .package(url: "https://github.com/apple/swift-nio", from: "2.101.0"),
    ],
    targets: [
        .executableTarget(
            name: "NTPFuzz",
            dependencies: [
                .product(name: "NTP", package: "belville"),
                .product(name: "NIOCore", package: "swift-nio"),
            ]
        )
    ]
)
