import XCTest
@testable import BlocksmithDomain
@testable import BlocksmithApplication
@testable import BlocksmithInfrastructure

final class MinecraftMetadataIntegrationTests: XCTestCase {
    private var tempRootURL: URL!
    private var paths: StoragePaths!

    override func setUp() {
        super.setUp()
        tempRootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("BlocksmithIntegrationTests-\(UUID().uuidString)", isDirectory: true)
        paths = StoragePaths(rootURL: tempRootURL)
    }

    override func tearDown() {
        if let tempRootURL {
            try? FileManager.default.removeItem(at: tempRootURL)
        }
        super.tearDown()
    }

    func testOfflineResolutionOfModernVanillaLegacyAndFabricProfiles() async throws {
        let fixturesDir = Self.fixturesDirectory
        let manifestData = try Data(contentsOf: fixturesDir.appendingPathComponent("Mojang/version_manifest_v2.json"))
        let v1214Data = try Data(contentsOf: fixturesDir.appendingPathComponent("Mojang/1.21.4.json"))
        let v1122Data = try Data(contentsOf: fixturesDir.appendingPathComponent("Mojang/1.12.2.json"))
        let assetIndexData = try Data(contentsOf: fixturesDir.appendingPathComponent("Mojang/asset_index_19.json"))
        let fabricProfileData = try Data(contentsOf: fixturesDir.appendingPathComponent("Fabric/fabric-1.21.4-profile.json"))

        let decoder = MojangJSONDecoder.makeDecoder()
        let manifest = try decoder.decode(VersionManifest.self, from: manifestData)

        let v1214URL = try XCTUnwrap(manifest.version(id: "1.21.4")?.url)
        let v1122URL = try XCTUnwrap(manifest.version(id: "1.12.2")?.url)
        let assetIndexURL = URL(string: "https://piston-meta.mojang.com/v1/packages/d382596ffed286a2dc2bba9040c3a0055d772aeb/19.json")!

        let httpClient = FixtureHTTPClient(routes: [
            MojangAPIClient.defaultManifestURL: HTTPResponse(statusCode: 200, data: manifestData),
            v1214URL: HTTPResponse(statusCode: 200, data: v1214Data),
            v1122URL: HTTPResponse(statusCode: 200, data: v1122Data),
            assetIndexURL: HTTPResponse(statusCode: 200, data: assetIndexData),
        ])

        let logger = OSLogLogger()
        let apiClient = MojangAPIClient(httpClient: httpClient, paths: paths, logger: logger)
        let coordinator = MinecraftVersionResolutionCoordinator(metadataProvider: apiClient, logger: logger)

        // 1. Resolve modern 1.21.4 Vanilla on Apple Silicon
        let resolved1214 = try await coordinator.resolveVersion(id: "1.21.4", in: .macOSAppleSilicon)
        XCTAssertEqual(resolved1214.mainClass, "net.minecraft.client.main.Main")
        XCTAssertEqual(resolved1214.requiredJavaMajorVersion, 21)
        XCTAssertTrue(resolved1214.libraries.contains { $0.coordinate.classifier == "natives-macos-arm64" && $0.isNative })
        XCTAssertFalse(resolved1214.libraries.contains { $0.coordinate.classifier == "natives-macos" })
        XCTAssertFalse(resolved1214.libraries.contains { $0.coordinate.classifier == "natives-windows" })

        let assetIndex = try await coordinator.fetchAssetIndex(for: resolved1214)
        XCTAssertEqual(assetIndex?.objects.count, 3)
        XCTAssertEqual(
            assetIndex?.objects["icons/icon_16x16.png"]?.relativeObjectPath,
            "bd/bdf48ef6b5d0d23bbb02e17d04865216179f510a"
        )

        // 2. Resolve legacy 1.12.2 Vanilla
        let resolved1122 = try await coordinator.resolveVersion(id: "1.12.2", in: .macOSAppleSilicon)
        XCTAssertEqual(resolved1122.requiredJavaMajorVersion, 8)
        XCTAssertNotNil(resolved1122.legacyMinecraftArguments)
        XCTAssertTrue(resolved1122.libraries.contains { $0.coordinate.classifier == "natives-osx" && $0.isNative })

        // 3. Resolve Fabric 1.21.4 profile inheriting from 1.21.4
        let fabricMetadata = try decoder.decode(MinecraftVersionMetadata.self, from: fabricProfileData)
        let resolvedFabric = try await coordinator.resolveProfile(fabricMetadata, in: .macOSAppleSilicon)
        XCTAssertEqual(resolvedFabric.inheritanceChain, ["fabric-loader-0.16.9-1.21.4", "1.21.4"])
        XCTAssertEqual(resolvedFabric.mainClass, "net.fabricmc.loader.impl.launch.knot.KnotClient")
        XCTAssertEqual(resolvedFabric.requiredJavaMajorVersion, 21)

        let guavaVersions = resolvedFabric.libraries.filter { $0.coordinate.artifact == "guava" }.map(\.coordinate.version)
        XCTAssertEqual(guavaVersions, ["33.4.0-jre"])
        XCTAssertTrue(resolvedFabric.libraries.contains { $0.coordinate.artifact == "fabric-loader" })
    }

    private static var fixturesDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
    }
}

actor FixtureHTTPClient: HTTPClient {
    private let routes: [URL: HTTPResponse]

    init(routes: [URL: HTTPResponse]) {
        self.routes = routes
    }

    func data(for request: HTTPRequest) async throws -> HTTPResponse {
        guard let response = routes[request.url] else {
            return HTTPResponse(statusCode: 404, data: Data())
        }
        return response
    }
}
