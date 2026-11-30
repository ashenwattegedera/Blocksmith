import XCTest
@testable import BlocksmithInfrastructure
@testable import BlocksmithDomain

final class LocalInstanceArchiverTests: XCTestCase {
    private var tempRootURL: URL!
    private var paths: StoragePaths!
    private var repository: FileInstanceRepository!
    private var archiver: LocalInstanceArchiver!

    override func setUp() {
        super.setUp()
        tempRootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("BlocksmithArchiverTests-\(UUID().uuidString)", isDirectory: true)
        paths = StoragePaths(rootURL: tempRootURL)
        repository = FileInstanceRepository(paths: paths)
        archiver = LocalInstanceArchiver(paths: paths, logger: SilentLogger())
    }

    override func tearDown() {
        if let tempRootURL {
            try? FileManager.default.removeItem(at: tempRootURL)
        }
        super.tearDown()
    }

    func testExportAndImportRoundTripRestoresInstanceStripsJavaOverrideAndExcludesLogs() async throws {
        let source = MinecraftInstance(
            name: "Portable Fabric",
            gameVersion: "1.21.4",
            loader: LoaderConfiguration(type: .fabric, version: "0.16.9"),
            javaPath: URL(fileURLWithPath: "/Library/Java/host-only/bin/java"),
            minimumMemoryMB: 1024,
            maximumMemoryMB: 6144,
            jvmArguments: ["-XX:+UseG1GC"],
            iconName: "sparkles",
            lastPlayedAt: Date()
        )
        try await repository.saveInstance(source)

        let gameDir = repository.gameDirectoryURL(for: source)
        let worldDir = gameDir.appendingPathComponent("saves/HomeWorld", isDirectory: true)
        try FileManager.default.createDirectory(at: worldDir, withIntermediateDirectories: true)
        try Data("save-bytes".utf8).write(to: worldDir.appendingPathComponent("level.dat"))
        try Data("fabric-api".utf8).write(to: gameDir.appendingPathComponent("mods/fabric-api.jar"))
        try Data(#"{"fov":90}"#.utf8).write(to: gameDir.appendingPathComponent("config/settings.json"))
        try Data("lang:en_us\n".utf8).write(to: gameDir.appendingPathComponent("options.txt"))
        try Data("old-log".utf8).write(to: paths.instanceLogsDirectory(for: source.id).appendingPathComponent("latest.log"))

        let exportURL = tempRootURL.appendingPathComponent("exports/Portable-Fabric.blocksmith.zip")
        let producedURL = try await archiver.exportInstance(
            source,
            to: exportURL,
            options: InstanceExportOptions()
        )
        XCTAssertEqual(producedURL, exportURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: exportURL.path))
        XCTAssertTrue(try stagingContents().isEmpty)

        let imported = try await archiver.importInstance(from: exportURL, resolvedName: "Imported Fabric")
        XCTAssertNotEqual(imported.id, source.id)
        XCTAssertEqual(imported.name, "Imported Fabric")
        XCTAssertEqual(imported.gameVersion, "1.21.4")
        XCTAssertEqual(imported.loader, source.loader)
        XCTAssertEqual(imported.minimumMemoryMB, 1024)
        XCTAssertEqual(imported.maximumMemoryMB, 6144)
        XCTAssertEqual(imported.jvmArguments, ["-XX:+UseG1GC"])
        XCTAssertEqual(imported.iconName, "sparkles")
        XCTAssertNil(imported.javaPath)
        XCTAssertNil(imported.lastPlayedAt)

        let importedGameDir = repository.gameDirectoryURL(for: imported)
        XCTAssertEqual(
            try Data(contentsOf: importedGameDir.appendingPathComponent("saves/HomeWorld/level.dat")),
            Data("save-bytes".utf8)
        )
        XCTAssertEqual(
            try Data(contentsOf: importedGameDir.appendingPathComponent("mods/fabric-api.jar")),
            Data("fabric-api".utf8)
        )
        XCTAssertEqual(
            try Data(contentsOf: importedGameDir.appendingPathComponent("config/settings.json")),
            Data(#"{"fov":90}"#.utf8)
        )
        XCTAssertEqual(
            try Data(contentsOf: importedGameDir.appendingPathComponent("options.txt")),
            Data("lang:en_us\n".utf8)
        )
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: paths.instanceLogsDirectory(for: imported.id).appendingPathComponent("latest.log").path
            )
        )
        XCTAssertTrue(try stagingContents().isEmpty)
    }

    func testExportOptionsFilterSavesAndModsWhilePreservingConfig() async throws {
        let source = MinecraftInstance(name: "Config Only", gameVersion: "1.21.4")
        try await repository.saveInstance(source)

        let gameDir = repository.gameDirectoryURL(for: source)
        let worldDir = gameDir.appendingPathComponent("saves/BigWorld", isDirectory: true)
        try FileManager.default.createDirectory(at: worldDir, withIntermediateDirectories: true)
        try Data("huge-world".utf8).write(to: worldDir.appendingPathComponent("level.dat"))
        try Data("mod".utf8).write(to: gameDir.appendingPathComponent("mods/large.jar"))
        try Data("cfg".utf8).write(to: gameDir.appendingPathComponent("config/small.cfg"))

        let exportURL = tempRootURL.appendingPathComponent("filtered.blocksmith.zip")
        _ = try await archiver.exportInstance(
            source,
            to: exportURL,
            options: InstanceExportOptions(includeSaves: false, includeMods: false, includeConfig: true)
        )

        let imported = try await archiver.importInstance(from: exportURL, resolvedName: "Filtered Import")
        let importedGameDir = repository.gameDirectoryURL(for: imported)
        XCTAssertFalse(FileManager.default.fileExists(atPath: importedGameDir.appendingPathComponent("saves/BigWorld/level.dat").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: importedGameDir.appendingPathComponent("mods/large.jar").path))
        XCTAssertEqual(
            try Data(contentsOf: importedGameDir.appendingPathComponent("config/small.cfg")),
            Data("cfg".utf8)
        )
    }

    func testImportBlocksZipSlipTraversalAndSymlinkEntriesWithoutWritingFiles() async throws {
        let traversalZipURL = tempRootURL.appendingPathComponent("zip-slip.zip")
        let escapedTarget = tempRootURL.appendingPathComponent("escaped-pwn.txt")
        let manifestJSON = #"{"schemaVersion":1,"format":"blocksmith-instance","exportedAt":"2026-11-30T12:00:00Z","instance":{"schemaVersion":1,"id":"11111111-1111-1111-1111-111111111111","name":"Malicious","gameVersion":"1.21.4","minimumMemoryMB":512,"maximumMemoryMB":4096,"jvmArguments":[],"gameArguments":[],"relativeGameDirectory":"minecraft","createdAt":"2026-11-30T12:00:00Z"}}"#

        try await buildMaliciousZip(
            at: traversalZipURL,
            pythonScript: """
            import zipfile
            zf = zipfile.ZipFile(r'\(traversalZipURL.path)', 'w')
            zf.writestr('blocksmith-instance.json', '''\(manifestJSON)''')
            zf.writestr('../escaped-pwn.txt', 'pwned')
            zf.close()
            """
        )

        do {
            _ = try await archiver.importInstance(from: traversalZipURL, resolvedName: nil)
            XCTFail("Expected unsafeArchiveEntry for Zip-slip")
        } catch let error as InstanceError {
            guard case .unsafeArchiveEntry = error else {
                XCTFail("Unexpected error: \(error)")
                return
            }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: escapedTarget.path))
        let remainingAfterSlip = try await repository.listInstances()
        XCTAssertTrue(remainingAfterSlip.isEmpty)
        XCTAssertTrue(try stagingContents().isEmpty)

        // Symlink entry inside ZIP must also be blocked prior to extraction.
        let symlinkZipURL = tempRootURL.appendingPathComponent("symlink.zip")
        try await buildMaliciousZip(
            at: symlinkZipURL,
            pythonScript: """
            import zipfile
            zf = zipfile.ZipFile(r'\(symlinkZipURL.path)', 'w')
            zf.writestr('blocksmith-instance.json', '''\(manifestJSON)''')
            zi = zipfile.ZipInfo('minecraft/evil-symlink')
            zi.create_system = 3
            zi.external_attr = (0o120777 << 16)
            zf.writestr(zi, '/etc/passwd')
            zf.close()
            """
        )

        do {
            _ = try await archiver.importInstance(from: symlinkZipURL, resolvedName: nil)
            XCTFail("Expected unsafeArchiveEntry for symlink")
        } catch let error as InstanceError {
            guard case .unsafeArchiveEntry = error else {
                XCTFail("Unexpected error: \(error)")
                return
            }
        }
        XCTAssertTrue(try stagingContents().isEmpty)
    }

    func testImportRejectsArchiveMissingManifest() async throws {
        let missingManifestZip = tempRootURL.appendingPathComponent("no-manifest.zip")
        try await buildMaliciousZip(
            at: missingManifestZip,
            pythonScript: """
            import zipfile
            zf = zipfile.ZipFile(r'\(missingManifestZip.path)', 'w')
            zf.writestr('minecraft/options.txt', 'fov:70')
            zf.close()
            """
        )

        do {
            _ = try await archiver.importInstance(from: missingManifestZip, resolvedName: nil)
            XCTFail("Expected invalidArchive error")
        } catch let error as InstanceError {
            guard case .invalidArchive = error else {
                XCTFail("Unexpected error: \(error)")
                return
            }
        }
    }

    // MARK: - Helpers

    private func buildMaliciousZip(at url: URL, pythonScript: String) async throws {
        try FileManager.default.createDirectory(at: tempRootURL, withIntermediateDirectories: true)
        let runner = FoundationSubprocessRunner()
        let result = try await runner.run(
            executableURL: URL(fileURLWithPath: "/usr/bin/python3"),
            arguments: ["-c", pythonScript],
            workingDirectoryURL: nil
        )
        XCTAssertEqual(result.exitCode, 0, "python3 failed: \(result.stderr)")
    }

    private func stagingContents() throws -> [URL] {
        guard FileManager.default.fileExists(atPath: paths.stagingDirectory.path) else {
            return []
        }
        return try FileManager.default.contentsOfDirectory(
            at: paths.stagingDirectory,
            includingPropertiesForKeys: nil
        )
    }
}
