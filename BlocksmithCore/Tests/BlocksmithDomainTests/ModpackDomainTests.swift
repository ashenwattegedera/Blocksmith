import XCTest
@testable import BlocksmithDomain

final class ModpackDomainTests: XCTestCase {
    func testModpackDiffCalculatorComputesAddsUpdatesRemovalsAndPreservesSaves() {
        let current = ModpackMetadata(
            provider: .modrinth,
            format: .modrinthMrpack,
            projectID: "pack-1",
            versionID: "v1",
            versionName: "1.0.0",
            packName: "Test Pack",
            managedFiles: [
                ModpackManagedFile(
                    relativePath: "mods/unchanged.jar",
                    sha1: "1111",
                    sha512: "aaaa",
                    fileSize: 100
                ),
                ModpackManagedFile(
                    relativePath: "mods/updated.jar",
                    sha1: "2222",
                    sha512: "bbbb",
                    fileSize: 200
                ),
                ModpackManagedFile(
                    relativePath: "mods/removed.jar",
                    sha1: "3333",
                    sha512: "cccc",
                    fileSize: 300
                ),
                // Even if a manifest somehow recorded a saves/ entry, diff calculator must never schedule it for removal.
                ModpackManagedFile(
                    relativePath: "saves/MyWorld/level.dat",
                    sha1: "4444",
                    isOverride: false
                ),
                // Overrides must not be deleted automatically as stale mod entries.
                ModpackManagedFile(
                    relativePath: "config/user-override.toml",
                    sha1: "5555",
                    isOverride: true
                ),
            ]
        )

        let target = ParsedModpackArchive(
            format: .modrinthMrpack,
            provider: .modrinth,
            name: "Test Pack",
            versionName: "2.0.0",
            gameVersion: "1.21.4",
            loader: LoaderConfiguration(type: .fabric, version: "0.16.10"),
            files: [
                ModpackFileReference(
                    relativePath: "mods/unchanged.jar",
                    downloads: [URL(string: "https://cdn.example.test/unchanged.jar")!],
                    sha1: "1111",
                    sha512: "aaaa",
                    fileSize: 100
                ),
                ModpackFileReference(
                    relativePath: "mods/updated.jar",
                    downloads: [URL(string: "https://cdn.example.test/updated.jar")!],
                    sha1: "9999",
                    sha512: "dddd",
                    fileSize: 250
                ),
                ModpackFileReference(
                    relativePath: "mods/added.jar",
                    downloads: [URL(string: "https://cdn.example.test/added.jar")!],
                    sha1: "7777",
                    sha512: "eeee",
                    fileSize: 350
                ),
            ]
        )

        let diff = ModpackDiffCalculator.computeDiff(currentMetadata: current, targetArchive: target)

        XCTAssertTrue(diff.hasChanges)
        XCTAssertEqual(diff.currentVersion, "1.0.0")
        XCTAssertEqual(diff.targetVersion, "2.0.0")
        XCTAssertEqual(diff.unchangedCount, 1)
        XCTAssertEqual(diff.filesToAdd.map(\.relativePath), ["mods/added.jar"])
        XCTAssertEqual(diff.filesToUpdate.map(\.relativePath), ["mods/updated.jar"])
        XCTAssertEqual(diff.filesToRemove, ["mods/removed.jar"])
        XCTAssertFalse(diff.filesToRemove.contains("saves/MyWorld/level.dat"))
        XCTAssertFalse(diff.filesToRemove.contains("config/user-override.toml"))
    }

    func testModpackProviderRegistryResolvesAndRejectsMissingProviders() throws {
        let local = StubModpackProvider(providerType: .localArchive, isConfigured: true)
        let unconfiguredCF = StubModpackProvider(providerType: .curseforge, isConfigured: false)
        let registry = ModpackProviderRegistry(providers: [local, unconfiguredCF])

        XCTAssertEqual(registry.availableProviders, [.localArchive, .curseforge])
        XCTAssertTrue(registry.isConfigured(.localArchive))
        XCTAssertFalse(registry.isConfigured(.curseforge))
        XCTAssertFalse(registry.isConfigured(.modrinth))

        let resolved = try registry.provider(for: .localArchive)
        XCTAssertEqual(resolved.providerType, .localArchive)

        XCTAssertThrowsError(try registry.provider(for: .modrinth)) { error in
            XCTAssertEqual(error as? ModpackError, .unsupportedProvider(.modrinth))
        }
    }

    func testMinecraftInstanceBackwardCompatibleDecodingWithoutModpackField() throws {
        let legacyJSON = """
        {
          "schemaVersion": 1,
          "id": "11111111-1111-1111-1111-111111111111",
          "name": "Legacy Instance",
          "gameVersion": "1.21.4",
          "minimumMemoryMB": 512,
          "maximumMemoryMB": 4096,
          "jvmArguments": [],
          "gameArguments": [],
          "relativeGameDirectory": "minecraft",
          "createdAt": 0
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(MinecraftInstance.self, from: legacyJSON)
        XCTAssertEqual(decoded.name, "Legacy Instance")
        XCTAssertNil(decoded.modpack)
        XCTAssertFalse(decoded.isModpack)
    }
}

private struct StubModpackProvider: ModpackProvider {
    let providerType: ModpackProviderType
    let isConfigured: Bool

    func search(query: String) async throws -> [Modpack] { [] }
    func getVersions(for modpack: Modpack) async throws -> [ModpackVersion] { [] }
    func download(_ version: ModpackVersion) async throws -> URL {
        URL(fileURLWithPath: "/tmp/stub.mrpack")
    }
}
