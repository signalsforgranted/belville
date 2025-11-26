// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "belville",
    products: [
        .library(
            name: "NTP",
            targets: ["NTP"]
        ),
        .executable(
            name: "belville",
            targets: ["belville"]
        ),
        .executable(
            name: "arnold",
            targets: ["arnold"]
        ),
    ],
    dependencies: [
        .package(
            url: "https://github.com/apple/swift-argument-parser.git",
            from: "1.2.0"
        ),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.81.0"),
        .package(url: "https://github.com/swiftlang/swift-docc-plugin", from: "1.1.0")
    ],
    targets: [
        .target(
            name: "NTP",
            dependencies: [
                .product(name: "NIOCore", package: "swift-nio")
            ]
        ),
        .executableTarget(
            name: "belville",
            dependencies: [
                "NTP",
                .product(
                    name: "ArgumentParser",
                    package: "swift-argument-parser"
                ),
            ]
        ),
        .executableTarget(
            name: "arnold",
            dependencies: [
                "NTP",
                .product(
                    name: "ArgumentParser",
                    package: "swift-argument-parser"
                ),
            ]
        ),
        .testTarget(
            name: "NTPTests",
            dependencies: ["NTP"],
            resources: [
                .copy("Fixtures")
            ]
        ),
    ]
)
