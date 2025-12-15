// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "FuzzTesting",
    dependencies: [
        .package(name: "belville", path: ".."),
        .package(url: "https://github.com/apple/swift-nio", from: "2.91.0"),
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
