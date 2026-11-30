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
}
