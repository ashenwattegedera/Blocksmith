import XCTest
@testable import BlocksmithInfrastructure
@testable import BlocksmithDomain

final class FileSettingsRepositoryTests: XCTestCase {
    private var tempRootURL: URL!
    private var paths: StoragePaths!
    private var repository: FileSettingsRepository!

    override func setUp() {
        super.setUp()
        tempRootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("BlocksmithSettingsTests-\(UUID().uuidString)", isDirectory: true)
        paths = StoragePaths(rootURL: tempRootURL)
        repository = FileSettingsRepository(paths: paths)
    }

    override func tearDown() {
        if let tempRootURL {
            try? FileManager.default.removeItem(at: tempRootURL)
        }
        super.tearDown()
    }

    func testLoadReturnsDefaultsWhenFileMissing() async throws {
        let loaded = try await repository.loadSettings()
        XCTAssertEqual(loaded, .default)
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.settingsFileURL.path))
    }

    func testSaveAndReloadSettings() async throws {
        var custom = LauncherSettings.default
        custom.defaultMinimumMemoryMB = 2048
        custom.defaultMaximumMemoryMB = 8192
        custom.maxConcurrentDownloads = 12
        custom.showConsoleOnLaunch = true

        try await repository.saveSettings(custom)
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.settingsFileURL.path))

        let reloaded = try await repository.loadSettings()
        XCTAssertEqual(reloaded, custom)
    }

    func testRejectsFutureSchemaVersion() async throws {
        try FileManager.default.createDirectory(at: paths.configDirectory, withIntermediateDirectories: true)
        let futureJSON = """
        {
          "schemaVersion": 77,
          "defaultMinimumMemoryMB": 512,
          "defaultMaximumMemoryMB": 4096
        }
        """
        try futureJSON.data(using: .utf8)!.write(to: paths.settingsFileURL)

        do {
            _ = try await repository.loadSettings()
            XCTFail("Expected unsupportedSchemaVersion")
        } catch let error as StorageError {
            XCTAssertEqual(
                error,
                .unsupportedSchemaVersion(found: 77, supported: LauncherSettings.currentSchemaVersion)
            )
        }
    }
}
