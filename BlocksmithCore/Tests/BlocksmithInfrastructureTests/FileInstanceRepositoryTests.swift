import XCTest
@testable import BlocksmithInfrastructure
@testable import BlocksmithDomain

final class FileInstanceRepositoryTests: XCTestCase {
    private var tempRootURL: URL!
    private var paths: StoragePaths!
    private var repository: FileInstanceRepository!

    override func setUp() {
        super.setUp()
        tempRootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("BlocksmithTests-\(UUID().uuidString)", isDirectory: true)
        paths = StoragePaths(rootURL: tempRootURL)
        repository = FileInstanceRepository(paths: paths)
    }

    override func tearDown() {
        if let tempRootURL {
            try? FileManager.default.removeItem(at: tempRootURL)
        }
        super.tearDown()
    }

    func testListEmptyReturnsEmptyArray() async throws {
        let instances = try await repository.listInstances()
        XCTAssertTrue(instances.isEmpty)
    }

    func testSaveCreatesDirectoriesAndPersistsAtomically() async throws {
        let instance = MinecraftInstance(
            name: "Vanilla 1.21.4",
            gameVersion: "1.21.4",
            loader: LoaderConfiguration(type: .fabric, version: "0.16.9"),
            minimumMemoryMB: 1024,
            maximumMemoryMB: 4096,
            iconName: "cube.fill"
        )

        try await repository.saveInstance(instance)

        let configURL = paths.instanceConfigURL(for: instance.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: configURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.instanceMetadataDirectory(for: instance.id).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.instanceLogsDirectory(for: instance.id).path))

        let gameDir = repository.gameDirectoryURL(for: instance)
        for folder in ["mods", "config", "saves", "resourcepacks", "shaderpacks"] {
            let folderURL = gameDir.appendingPathComponent(folder, isDirectory: true)
            XCTAssertTrue(FileManager.default.fileExists(atPath: folderURL.path), "Missing \(folder)")
        }

        let loaded = try await repository.loadInstance(id: instance.id)
        XCTAssertEqual(loaded.id, instance.id)
        XCTAssertEqual(loaded.name, instance.name)
        XCTAssertEqual(loaded.loader, instance.loader)

        let listed = try await repository.listInstances()
        XCTAssertEqual(listed.count, 1)
        XCTAssertEqual(listed.first?.id, instance.id)
    }

    func testOverwriteAndDeleteInstance() async throws {
        var instance = MinecraftInstance(name: "Initial", gameVersion: "1.21.4")
        try await repository.saveInstance(instance)

        instance.name = "Updated"
        instance.maximumMemoryMB = 8192
        try await repository.saveInstance(instance)

        let reloaded = try await repository.loadInstance(id: instance.id)
        XCTAssertEqual(reloaded.name, "Updated")
        XCTAssertEqual(reloaded.maximumMemoryMB, 8192)

        try await repository.deleteInstance(id: instance.id)
        let listAfterDelete = try await repository.listInstances()
        XCTAssertTrue(listAfterDelete.isEmpty)

        do {
            _ = try await repository.loadInstance(id: instance.id)
            XCTFail("Expected notFound")
        } catch let error as InstanceError {
            XCTAssertEqual(error, .notFound(instance.id))
        }
    }

    func testFutureSchemaVersionIsRejectedWithoutOverwriting() async throws {
        let id = UUID()
        let instanceDir = paths.instanceDirectory(for: id)
        try FileManager.default.createDirectory(at: instanceDir, withIntermediateDirectories: true)

        let futureJSON = """
        {
          "schemaVersion": 99,
          "id": "\(id.uuidString)",
          "name": "Future Instance",
          "gameVersion": "2.0.0"
        }
        """
        let configURL = paths.instanceConfigURL(for: id)
        try futureJSON.data(using: .utf8)!.write(to: configURL)

        do {
            _ = try await repository.loadInstance(id: id)
            XCTFail("Expected unsupportedSchemaVersion")
        } catch let error as StorageError {
            XCTAssertEqual(
                error,
                .unsupportedSchemaVersion(found: 99, supported: MinecraftInstance.currentSchemaVersion)
            )
        }

        let preserved = try String(contentsOf: configURL, encoding: .utf8)
        XCTAssertEqual(preserved, futureJSON)
    }

    func testCloneCopiesIsolatedMinecraftFilesWithoutDuplicatingSharedCacheOrLogs() async throws {
        let source = MinecraftInstance(
            name: "Source Survival",
            gameVersion: "1.21.4",
            loader: LoaderConfiguration(type: .fabric, version: "0.16.9"),
            minimumMemoryMB: 1024,
            maximumMemoryMB: 4096,
            iconName: "flame.fill"
        )
        try await repository.saveInstance(source)

        // Seed isolated game files, resolved metadata, old logs, and global shared directories.
        let sourceGameDir = repository.gameDirectoryURL(for: source)
        let worldDir = sourceGameDir.appendingPathComponent("saves/MyWorld", isDirectory: true)
        try FileManager.default.createDirectory(at: worldDir, withIntermediateDirectories: true)
        let levelURL = worldDir.appendingPathComponent("level.dat")
        try Data("world-seed-data".utf8).write(to: levelURL)

        let modURL = sourceGameDir.appendingPathComponent("mods/sodium.jar")
        try Data("mod-jar-bytes".utf8).write(to: modURL)

        let configURL = sourceGameDir.appendingPathComponent("config/sodium.json")
        try Data(#"{"vsync":true}"#.utf8).write(to: configURL)

        let oldLogURL = paths.instanceLogsDirectory(for: source.id).appendingPathComponent("old.log")
        try Data("old log content".utf8).write(to: oldLogURL)

        let resolvedMetaURL = paths.instanceMetadataDirectory(for: source.id).appendingPathComponent("resolved_version.json")
        try Data(#"{"versionID":"1.21.4"}"#.utf8).write(to: resolvedMetaURL)

        try FileManager.default.createDirectory(at: paths.assetsDirectory, withIntermediateDirectories: true)
        try Data("shared-asset".utf8).write(to: paths.assetsDirectory.appendingPathComponent("shared.bin"))
        try FileManager.default.createDirectory(at: paths.librariesDirectory, withIntermediateDirectories: true)
        try Data("shared-lib".utf8).write(to: paths.librariesDirectory.appendingPathComponent("shared.jar"))

        let cloned = MinecraftInstance(
            name: "Cloned Survival",
            gameVersion: source.gameVersion,
            loader: source.loader,
            minimumMemoryMB: source.minimumMemoryMB,
            maximumMemoryMB: source.maximumMemoryMB,
            iconName: source.iconName
        )
        try await repository.cloneInstance(sourceID: source.id, clonedInstance: cloned)

        let clonedGameDir = repository.gameDirectoryURL(for: cloned)
        let clonedLevelURL = clonedGameDir.appendingPathComponent("saves/MyWorld/level.dat")
        let clonedModURL = clonedGameDir.appendingPathComponent("mods/sodium.jar")
        let clonedConfigURL = clonedGameDir.appendingPathComponent("config/sodium.json")
        XCTAssertEqual(try Data(contentsOf: clonedLevelURL), Data("world-seed-data".utf8))
        XCTAssertEqual(try Data(contentsOf: clonedModURL), Data("mod-jar-bytes".utf8))
        XCTAssertEqual(try Data(contentsOf: clonedConfigURL), Data(#"{"vsync":true}"#.utf8))

        // Mutating cloned file must remain completely isolated from source.
        try Data("modified-cloned-world".utf8).write(to: clonedLevelURL)
        XCTAssertEqual(try Data(contentsOf: levelURL), Data("world-seed-data".utf8))

        // Resolved metadata is preserved, while logs and shared global caches are NOT duplicated.
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: paths.instanceMetadataDirectory(for: cloned.id).appendingPathComponent("resolved_version.json").path
            )
        )
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: paths.instanceLogsDirectory(for: cloned.id).appendingPathComponent("old.log").path
            )
        )
        let clonedInstanceRoot = paths.instanceDirectory(for: cloned.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: clonedInstanceRoot.appendingPathComponent("assets").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: clonedInstanceRoot.appendingPathComponent("libraries").path))
    }

    func testCloneMissingSourceThrowsNotFoundAndLeavesNoOrphanDirectory() async throws {
        let missingID = UUID()
        let cloned = MinecraftInstance(name: "Orphan Attempt", gameVersion: "1.21.4")

        do {
            try await repository.cloneInstance(sourceID: missingID, clonedInstance: cloned)
            XCTFail("Expected notFound error")
        } catch let error as InstanceError {
            XCTAssertEqual(error, .notFound(missingID))
        }

        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.instanceDirectory(for: cloned.id).path))
    }
}
