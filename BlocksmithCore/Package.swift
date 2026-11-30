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
        .library(
            name: "BlocksmithInfrastructure",
            targets: ["BlocksmithInfrastructure"]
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
        .target(
            name: "BlocksmithInfrastructure",
            dependencies: ["BlocksmithDomain"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "BlocksmithDomainTests",
            dependencies: ["BlocksmithDomain"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "BlocksmithApplicationTests",
            dependencies: ["BlocksmithApplication", "BlocksmithDomain"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "BlocksmithInfrastructureTests",
            dependencies: ["BlocksmithInfrastructure", "BlocksmithDomain"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "BlocksmithIntegrationTests",
            dependencies: ["BlocksmithDomain", "BlocksmithApplication", "BlocksmithInfrastructure"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
