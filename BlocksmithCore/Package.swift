// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "BlocksmithCore",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "BlocksmithDomain",
            targets: ["BlocksmithDomain"]
        ),
        .library(
            name: "BlocksmithApplication",
            targets: ["BlocksmithApplication"]
        ),
    ],
    targets: [
        .target(
            name: "BlocksmithDomain",
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .target(
            name: "BlocksmithApplication",
            dependencies: ["BlocksmithDomain"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
