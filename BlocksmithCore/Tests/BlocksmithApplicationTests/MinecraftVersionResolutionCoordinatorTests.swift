import XCTest
@testable import BlocksmithApplication
@testable import BlocksmithDomain

final class MinecraftVersionResolutionCoordinatorTests: XCTestCase {
    func testResolvesMultiStepInheritanceAndAssetIndex() async throws {
        let root = MinecraftVersionMetadata(
            id: "1.21.4",
            mainClass: "net.minecraft.client.main.Main",
            libraries: [
                MinecraftLibrary(name: "com.mojang:brigadier:1.3.10"),
            ],
            assetIndex: AssetIndexReference(
                id: "19",
                sha1: "abc",
                size: 10,
                url: URL(string: "https://example.com/19.json")!
            ),
            javaVersion: JavaVersionRequirement(majorVersion: 21)
        )
        let child = MinecraftVersionMetadata(
            id: "fabric-1.21.4",
            inheritsFrom: "1.21.4",
            mainClass: "net.fabricmc.loader.impl.launch.knot.KnotClient",
            libraries: [
                MinecraftLibrary(name: "net.fabricmc:fabric-loader:0.16.9"),
            ]
        )

        let expectedAssetIndex = AssetIndex(
            objects: ["icons/icon.png": AssetObject(hash: "123456", size: 64)]
        )
        let provider = MockMetadataProvider(
            manifest: VersionManifest(
                latest: .init(release: "1.21.4", snapshot: "1.21.4"),
                versions: []
            ),
            versions: ["1.21.4": root, "fabric-1.21.4": child],
            assetIndexes: ["19": expectedAssetIndex]
        )
        let coordinator = MinecraftVersionResolutionCoordinator(
            metadataProvider: provider,
            logger: NoOpLogger()
        )

        let resolved = try await coordinator.resolveProfile(child, in: .macOSAppleSilicon, forceRefresh: false)
        XCTAssertEqual(resolved.inheritanceChain, ["fabric-1.21.4", "1.21.4"])
        XCTAssertEqual(resolved.mainClass, "net.fabricmc.loader.impl.launch.knot.KnotClient")
        XCTAssertEqual(resolved.libraries.count, 2)

        let loadedAssets = try await coordinator.fetchAssetIndex(for: resolved)
        XCTAssertEqual(loadedAssets, expectedAssetIndex)
    }

    func testDetectsCyclicInheritance() async {
        let a = MinecraftVersionMetadata(id: "a", inheritsFrom: "b", mainClass: "Main")
        let b = MinecraftVersionMetadata(id: "b", inheritsFrom: "a", mainClass: "Main")
        let provider = MockMetadataProvider(
            manifest: VersionManifest(latest: .init(release: "a", snapshot: "a"), versions: []),
            versions: ["a": a, "b": b]
        )
        let coordinator = MinecraftVersionResolutionCoordinator(
            metadataProvider: provider,
            logger: NoOpLogger()
        )

        do {
            _ = try await coordinator.resolveVersion(id: "a")
            XCTFail("Expected cyclicInheritance")
        } catch let error as MinecraftError {
            XCTAssertEqual(error, .cyclicInheritance(["a", "b", "a"]))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testMissingParentRaisesMissingParentVersion() async {
        let child = MinecraftVersionMetadata(id: "fabric", inheritsFrom: "1.99.9", mainClass: "Knot")
        let provider = MockMetadataProvider(
            manifest: VersionManifest(latest: .init(release: "1.21.4", snapshot: "1.21.4"), versions: []),
            versions: ["fabric": child]
        )
        let coordinator = MinecraftVersionResolutionCoordinator(
            metadataProvider: provider,
            logger: NoOpLogger()
        )

        do {
            _ = try await coordinator.resolveProfile(child)
            XCTFail("Expected missingParentVersion")
        } catch let error as MinecraftError {
            XCTAssertEqual(error, .missingParentVersion(childID: "fabric", parentID: "1.99.9"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}

actor MockMetadataProvider: MinecraftMetadataProviding {
    private let manifest: VersionManifest
    private let versions: [String: MinecraftVersionMetadata]
    private let assetIndexes: [String: AssetIndex]

    init(
        manifest: VersionManifest,
        versions: [String: MinecraftVersionMetadata],
        assetIndexes: [String: AssetIndex] = [:]
    ) {
        self.manifest = manifest
        self.versions = versions
        self.assetIndexes = assetIndexes
    }

    func fetchVersionManifest(forceRefresh: Bool) async throws -> VersionManifest {
        manifest
    }

    func fetchVersionMetadata(id: String, forceRefresh: Bool) async throws -> MinecraftVersionMetadata {
        guard let metadata = versions[id] else {
            throw MinecraftError.versionNotFound(id)
        }
        return metadata
    }

    func fetchAssetIndex(for reference: AssetIndexReference) async throws -> AssetIndex {
        guard let index = assetIndexes[reference.id] else {
            throw MinecraftError.versionNotFound(reference.id)
        }
        return index
    }
}
