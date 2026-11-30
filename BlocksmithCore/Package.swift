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
    ],
    targets: [
        .target(
            name: "BlocksmithDomain",
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
