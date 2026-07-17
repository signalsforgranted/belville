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
    name: "NTPBenchmarks",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(path: ".."),
        .package(url: "https://github.com/ordo-one/package-benchmark", .upToNextMajor(from: "1.4.0")),
    ],
    targets: [
        .executableTarget(
            name: "NTPBenchmarks",
            dependencies: [
                .product(name: "NTP", package: "belville"),
                .product(name: "Benchmark", package: "package-benchmark"),
            ],
            path: "Benchmarks/NTPBenchmark",
            resources: [
                .copy("Fixtures/")
            ],
            plugins: [
                .plugin(name: "BenchmarkPlugin", package: "package-benchmark")
            ]
        )
    ]
)
