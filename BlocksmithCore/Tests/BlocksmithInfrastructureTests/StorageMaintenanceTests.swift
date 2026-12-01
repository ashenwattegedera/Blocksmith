import XCTest
@testable import BlocksmithInfrastructure
@testable import BlocksmithDomain

final class StorageMaintenanceTests: XCTestCase {
    private var tempRootURL: URL!
    private var paths: StoragePaths!
    private var maintenance: StorageMaintenance!

    override func setUp() {
        super.setUp()
        tempRootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("BlocksmithStorageMaintenanceTests-\(UUID().uuidString)", isDirectory: true)
        paths = StoragePaths(rootURL: tempRootURL)
        maintenance = StorageMaintenance(paths: paths, logger: SilentLogger())
    }

    override func tearDown() {
        if let tempRootURL {
            try? FileManager.default.removeItem(at: tempRootURL)
        }
        super.tearDown()
    }

    func testCreateAndCleanupStagingDirectory() async throws {
        let operationID = UUID()
        let stagingDir = try await maintenance.createStagingDirectory(operationID: operationID)
        XCTAssertTrue(FileManager.default.fileExists(atPath: stagingDir.path))

        await maintenance.cleanupStagingDirectory(operationID: operationID)
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagingDir.path))
    }

    func testCleanupOrphanedStagingDirectoriesRemovesLeftovers() async throws {
        let op1 = try await maintenance.createStagingDirectory(operationID: UUID())
        let op2 = try await maintenance.createStagingDirectory(operationID: UUID())
        let strayPart = paths.stagingDirectory.appendingPathComponent("orphan.part")
        try Data("partial".utf8).write(to: strayPart)

        XCTAssertTrue(FileManager.default.fileExists(atPath: op1.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: op2.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: strayPart.path))

        let removed = await maintenance.cleanupOrphanedStagingDirectories()
        XCTAssertEqual(removed, 3)

        let remaining = try FileManager.default.contentsOfDirectory(
            at: paths.stagingDirectory,
            includingPropertiesForKeys: nil
        )
        XCTAssertTrue(remaining.isEmpty)
    }

    func testCommitResolvedProfilePersistsAtomicSnapshot() async throws {
        let instanceID = UUID()
        let operationID = UUID()
        _ = try await maintenance.createStagingDirectory(operationID: operationID)

        let snapshot = ResolvedMinecraftVersionSnapshot(
            versionID: "1.21.4",
            inheritanceChain: ["1.21.4"],
            mainClass: "net.minecraft.client.main.Main",
            assetsID: "19",
            requiredJavaMajorVersion: 21,
            clientJARRelativePath: "1.21.4/1.21.4.jar",
            libraryRelativePaths: ["com/example/lib/1.0/lib-1.0.jar"],
            nativeRelativePaths: []
        )

        try await maintenance.commitResolvedProfile(snapshot, for: instanceID, operationID: operationID)

        let resolvedURL = maintenance.instanceResolvedProfileURL(instanceID: instanceID)
        XCTAssertTrue(FileManager.default.fileExists(atPath: resolvedURL.path))

        let data = try Data(contentsOf: resolvedURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(ResolvedMinecraftVersionSnapshot.self, from: data)

        XCTAssertEqual(decoded.schemaVersion, ResolvedMinecraftVersionSnapshot.currentSchemaVersion)
        XCTAssertEqual(decoded.versionID, "1.21.4")
        XCTAssertEqual(decoded.requiredJavaMajorVersion, 21)
        XCTAssertEqual(decoded.libraryRelativePaths, ["com/example/lib/1.0/lib-1.0.jar"])
    }

    func testExtractNativeLibrariesUnpacksDylibAndSkipsExcludes() async throws {
        try FileManager.default.createDirectory(at: tempRootURL, withIntermediateDirectories: true)
        let archiveURL = tempRootURL.appendingPathComponent("natives-osx.jar")
        let runner = FoundationSubprocessRunner()
        let zipResult = try await runner.run(
            executableURL: URL(fileURLWithPath: "/usr/bin/python3"),
            arguments: [
                "-c",
                """
                import zipfile
                zf = zipfile.ZipFile(r'\(archiveURL.path)', 'w')
                zf.writestr('liblwjgl.dylib', 'dylib-bytes')
                zf.writestr('META-INF/MANIFEST.MF', 'Manifest-Version: 1.0')
                zf.close()
                """,
            ],
            workingDirectoryURL: nil
        )
        XCTAssertEqual(zipResult.exitCode, 0)

        let nativesDir = maintenance.nativesDirectoryURL(for: UUID(), versionID: "1.12.2")
        try await maintenance.extractNativeLibraries(
            [NativeLibraryExtractionItem(archiveURL: archiveURL, excludes: ["META-INF/"])],
            into: nativesDir
        )

        XCTAssertEqual(
            try Data(contentsOf: nativesDir.appendingPathComponent("liblwjgl.dylib")),
            Data("dylib-bytes".utf8)
        )
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: nativesDir.appendingPathComponent("META-INF/MANIFEST.MF").path
            )
        )
    }
}
