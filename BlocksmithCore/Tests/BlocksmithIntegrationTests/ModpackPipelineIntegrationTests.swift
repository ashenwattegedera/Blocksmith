import XCTest
@testable import BlocksmithDomain
@testable import BlocksmithApplication
@testable import BlocksmithInfrastructure

final class ModpackPipelineIntegrationTests: XCTestCase {
    private var tempRootURL: URL!
    private var paths: StoragePaths!

    override func setUp() {
        super.setUp()
        tempRootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("BlocksmithModpackIntegrationTests-\(UUID().uuidString)", isDirectory: true)
        paths = StoragePaths(rootURL: tempRootURL)
    }

    override func tearDown() {
        if let tempRootURL {
            try? FileManager.default.removeItem(at: tempRootURL)
        }
        super.tearDown()
    }

    func testMrpackInstallThenUpdateDiffPreservesUserSavesAndExtraMods() async throws {
        let sharedBytes = Data("fabric-api-v1-unchanged".utf8)
        let irisV1Bytes = Data("iris-v1-bytes".utf8)
        let irisV2Bytes = Data("iris-v2-bytes".utf8)
        let removedV1Bytes = Data("removed-in-v2".utf8)
        let addedV2Bytes = Data("lithium-added-in-v2".utf8)

        let v1MrpackURL = tempRootURL.appendingPathComponent("pack-v1.mrpack")
        try buildMrpack(
            at: tempRootURL.appendingPathComponent("pack-v1-src"),
            outputURL: v1MrpackURL,
            versionID: "1.0.0",
            name: "Blocksmith Optimized",
            gameVersion: "1.21.4",
            fabricVersion: "0.16.9",
            files: [
                ("mods/fabric-api.jar", "https://cdn.test/fabric-api.jar", sharedBytes),
                ("mods/iris.jar", "https://cdn.test/iris-v1.jar", irisV1Bytes),
                ("mods/old-mod.jar", "https://cdn.test/old-mod.jar", removedV1Bytes),
            ],
            overrides: ["config/pack.txt": "v1-config"],
            clientOverrides: ["config/pack.txt": "v1-client-wins"]
        )

        let v2MrpackURL = tempRootURL.appendingPathComponent("pack-v2.mrpack")
        try buildMrpack(
            at: tempRootURL.appendingPathComponent("pack-v2-src"),
            outputURL: v2MrpackURL,
            versionID: "2.0.0",
            name: "Blocksmith Optimized",
            gameVersion: "1.21.4",
            fabricVersion: "0.16.10",
            files: [
                ("mods/fabric-api.jar", "https://cdn.test/fabric-api.jar", sharedBytes),
                ("mods/iris.jar", "https://cdn.test/iris-v2.jar", irisV2Bytes),
                ("mods/lithium.jar", "https://cdn.test/lithium.jar", addedV2Bytes),
            ],
            overrides: ["config/pack.txt": "v2-config"],
            clientOverrides: [:]
        )

        let v1MrpackBytes = try Data(contentsOf: v1MrpackURL)
        let v2MrpackBytes = try Data(contentsOf: v2MrpackURL)
        let store = PipelinePackStore(hasV2: false)

        let routes: [String: Data] = [
            "/fabric-api.jar": sharedBytes,
            "/iris-v1.jar": irisV1Bytes,
            "/iris-v2.jar": irisV2Bytes,
            "/old-mod.jar": removedV1Bytes,
            "/lithium.jar": addedV2Bytes,
            "/pack-v1.mrpack": v1MrpackBytes,
            "/pack-v2.mrpack": v2MrpackBytes,
        ]

        let httpClient = ModpackPipelineHTTPClient(
            store: store,
            binaryRoutes: routes,
            v1SHA1: SHA1Digest.hex(of: v1MrpackBytes),
            v1SHA512: SHA512Digest.hex(of: v1MrpackBytes),
            v1Size: v1MrpackBytes.count,
            v2SHA1: SHA1Digest.hex(of: v2MrpackBytes),
            v2SHA512: SHA512Digest.hex(of: v2MrpackBytes),
            v2Size: v2MrpackBytes.count
        )

        let instanceRepo = FileInstanceRepository(paths: paths)
        let settingsRepo = FileSettingsRepository(paths: paths)
        let contentRepo = FileInstanceContentRepository(paths: paths)
        let downloader = DownloadEngine(httpClient: httpClient, paths: paths, logger: PackPipelineSilentLogger())
        let archiveProcessor = ModpackArchiveProcessor(
            paths: paths,
            logger: PackPipelineSilentLogger(),
            allowedDownloadHosts: ["cdn.test"]
        )
        let modrinthProvider = ModrinthModpackProvider(
            httpClient: httpClient,
            downloader: downloader,
            paths: paths,
            logger: PackPipelineSilentLogger()
        )
        let coordinator = ModpackCoordinator(
            providerRegistry: ModpackProviderRegistry(providers: [modrinthProvider, LocalArchiveModpackProvider()]),
            archiveHandler: archiveProcessor,
            instanceRepository: instanceRepo,
            settingsRepository: settingsRepo,
            contentRepository: contentRepo,
            downloader: downloader,
            instanceArchiver: LocalInstanceArchiver(paths: paths, logger: PackPipelineSilentLogger()),
            logger: PackPipelineSilentLogger()
        )

        // 1. Search and install v1 from catalog
        let packs = try await coordinator.search(query: "Blocksmith Optimized", provider: .modrinth)
        XCTAssertEqual(packs.count, 1)

        let progressRecorder = LockedProgressRecorder()
        let installed = try await coordinator.installModpack(packs[0], version: nil, nameOverride: nil) { snapshot in
            progressRecorder.record(snapshot)
        }
        let snapshots = progressRecorder.snapshots
        XCTAssertFalse(snapshots.isEmpty)
        XCTAssertEqual(snapshots.first?.stage, .resolvingVersion)
        XCTAssertEqual(snapshots.last?.stage, .finalizing)
        XCTAssertEqual(snapshots.last?.fractionCompleted, 1.0)
        XCTAssertTrue(snapshots.contains { $0.stage == .downloadingFiles && $0.totalFiles == 3 })
        XCTAssertTrue(installed.isModpack)
        XCTAssertEqual(installed.gameVersion, "1.21.4")
        XCTAssertEqual(installed.loader, LoaderConfiguration(type: .fabric, version: "0.16.9"))

        let gameDir = instanceRepo.gameDirectoryURL(for: installed)
        XCTAssertEqual(try Data(contentsOf: gameDir.appendingPathComponent("mods/fabric-api.jar")), sharedBytes)
        XCTAssertEqual(try Data(contentsOf: gameDir.appendingPathComponent("mods/iris.jar")), irisV1Bytes)
        XCTAssertEqual(try Data(contentsOf: gameDir.appendingPathComponent("mods/old-mod.jar")), removedV1Bytes)
        XCTAssertEqual(
            try String(contentsOf: gameDir.appendingPathComponent("config/pack.txt"), encoding: .utf8),
            "v1-client-wins"
        )

        // User plays a world and drops in a custom mod
        try FileManager.default.createDirectory(at: gameDir.appendingPathComponent("saves/MyWorld"), withIntermediateDirectories: true)
        try Data("important-save".utf8).write(to: gameDir.appendingPathComponent("saves/MyWorld/level.dat"))
        try Data("user-mod".utf8).write(to: gameDir.appendingPathComponent("mods/user-extra.jar"))

        // 2. Publish v2, check update, preview diff, and apply update
        await store.publishV2()
        let availableUpdate = try await coordinator.checkForUpdate(for: installed)
        XCTAssertEqual(availableUpdate?.id, "mp-v2")

        let previewDiff = try await coordinator.previewUpdateDiff(for: installed, targetArchiveURL: v2MrpackURL)
        XCTAssertEqual(previewDiff.unchangedCount, 1)
        XCTAssertEqual(previewDiff.filesToUpdate.map(\.relativePath), ["mods/iris.jar"])
        XCTAssertEqual(previewDiff.filesToAdd.map(\.relativePath), ["mods/lithium.jar"])
        XCTAssertEqual(previewDiff.filesToRemove, ["mods/old-mod.jar"])

        let updated = try await coordinator.updateModpack(for: installed.id, to: try XCTUnwrap(availableUpdate))
        XCTAssertEqual(updated.modpack?.versionID, "mp-v2")
        XCTAssertEqual(updated.loader, LoaderConfiguration(type: .fabric, version: "0.16.10"))

        XCTAssertFalse(FileManager.default.fileExists(atPath: gameDir.appendingPathComponent("mods/old-mod.jar").path))
        XCTAssertEqual(try Data(contentsOf: gameDir.appendingPathComponent("mods/iris.jar")), irisV2Bytes)
        XCTAssertEqual(try Data(contentsOf: gameDir.appendingPathComponent("mods/lithium.jar")), addedV2Bytes)
        XCTAssertEqual(try Data(contentsOf: gameDir.appendingPathComponent("mods/fabric-api.jar")), sharedBytes)
        XCTAssertEqual(try Data(contentsOf: gameDir.appendingPathComponent("saves/MyWorld/level.dat")), Data("important-save".utf8))
        XCTAssertEqual(try Data(contentsOf: gameDir.appendingPathComponent("mods/user-extra.jar")), Data("user-mod".utf8))
    }

    func testPrismImportAndCurseForgeExternalDownloadRollbackLeaveCleanState() async throws {
        // 1. Prism import
        let prismSrc = tempRootURL.appendingPathComponent("prism-pipeline-src/MyPrismPack/.minecraft/mods", isDirectory: true)
        try FileManager.default.createDirectory(at: prismSrc, withIntermediateDirectories: true)
        let packRoot = tempRootURL.appendingPathComponent("prism-pipeline-src/MyPrismPack", isDirectory: true)
        try Data("name=Prism Pack\n".utf8).write(to: packRoot.appendingPathComponent("instance.cfg"))
        try Data("""
        { "formatVersion": 1, "components": [
          { "uid": "net.minecraft", "version": "1.21.4" },
          { "uid": "org.quiltmc.quilt-loader", "version": "0.27.1" }
        ]}
        """.utf8).write(to: packRoot.appendingPathComponent("mmc-pack.json"))
        try Data("prism-mod-bytes".utf8).write(to: packRoot.appendingPathComponent(".minecraft/mods/quilt-mod.jar"))

        let prismZip = tempRootURL.appendingPathComponent("prism-pipeline.zip")
        try zipDirectory(tempRootURL.appendingPathComponent("prism-pipeline-src"), to: prismZip)

        let instanceRepo = FileInstanceRepository(paths: paths)
        let settingsRepo = FileSettingsRepository(paths: paths)
        let contentRepo = FileInstanceContentRepository(paths: paths)
        let cfMockHTTP = ExternalCFModpackFileHTTPClient()
        let downloader = DownloadEngine(httpClient: cfMockHTTP, paths: paths, logger: PackPipelineSilentLogger())
        let cfProvider = CurseForgeModpackProvider(
            httpClient: cfMockHTTP,
            downloader: downloader,
            paths: paths,
            configuration: CurseForgeConfiguration(apiKey: "cf-key"),
            logger: PackPipelineSilentLogger()
        )
        let coordinator = ModpackCoordinator(
            providerRegistry: ModpackProviderRegistry(providers: [LocalArchiveModpackProvider(), PrismMultiMCModpackProvider(), cfProvider]),
            archiveHandler: ModpackArchiveProcessor(
                paths: paths,
                logger: PackPipelineSilentLogger(),
                allowedDownloadHosts: ["cdn.test"]
            ),
            curseForgeFileResolver: cfProvider,
            instanceRepository: instanceRepo,
            settingsRepository: settingsRepo,
            contentRepository: contentRepo,
            downloader: downloader,
            logger: PackPipelineSilentLogger()
        )

        let prismInstance = try await coordinator.importModpack(from: prismZip)
        XCTAssertTrue(prismInstance.isModpack)
        XCTAssertEqual(prismInstance.name, "Prism Pack")
        XCTAssertEqual(prismInstance.loader, LoaderConfiguration(type: .quilt, version: "0.27.1"))
        let prismModPath = instanceRepo.gameDirectoryURL(for: prismInstance).appendingPathComponent("mods/quilt-mod.jar")
        XCTAssertEqual(try Data(contentsOf: prismModPath), Data("prism-mod-bytes".utf8))

        // 2. CurseForge zip with external-only dependency cleans up partial instance on failure
        let cfSrc = tempRootURL.appendingPathComponent("cf-external-src", isDirectory: true)
        try FileManager.default.createDirectory(at: cfSrc, withIntermediateDirectories: true)
        try Data("""
        {
          "minecraft": { "version": "1.21.4", "modLoaders": [{ "id": "forge-54.0.0", "primary": true }] },
          "manifestType": "minecraftModpack",
          "name": "External Fail Pack",
          "version": "1.0.0",
          "files": [{ "projectID": 555, "fileID": 888, "required": true }]
        }
        """.utf8).write(to: cfSrc.appendingPathComponent("manifest.json"))
        let cfZip = tempRootURL.appendingPathComponent("cf-external.zip")
        try zipDirectory(cfSrc, to: cfZip)

        do {
            _ = try await coordinator.importModpack(from: cfZip)
            XCTFail("Expected externalDownloadRequired error")
        } catch let error as ModpackError {
            guard case .externalDownloadRequired = error else {
                XCTFail("Unexpected ModpackError: \(error)")
                return
            }
        }

        // Only the previously imported Prism Pack should exist; partial CF instance must be rolled back.
        let persisted = try await instanceRepo.listInstances()
        XCTAssertEqual(persisted.map(\.name), ["Prism Pack"])
    }

    // MARK: - Helpers

    private func buildMrpack(
        at sourceDir: URL,
        outputURL: URL,
        versionID: String,
        name: String,
        gameVersion: String,
        fabricVersion: String,
        files: [(path: String, url: String, data: Data)],
        overrides: [String: String],
        clientOverrides: [String: String]
    ) throws {
        try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
        let fileJSON = files.map { entry in
            let sha1 = SHA1Digest.hex(of: entry.data)
            let sha512 = SHA512Digest.hex(of: entry.data)
            return """
            {
              "path": "\(entry.path)",
              "hashes": { "sha1": "\(sha1)", "sha512": "\(sha512)" },
              "downloads": ["\(entry.url)"],
              "fileSize": \(entry.data.count)
            }
            """
        }.joined(separator: ",")

        let index = """
        {
          "formatVersion": 1,
          "game": "minecraft",
          "versionId": "\(versionID)",
          "name": "\(name)",
          "files": [\(fileJSON)],
          "dependencies": {
            "minecraft": "\(gameVersion)",
            "fabric-loader": "\(fabricVersion)"
          }
        }
        """
        try Data(index.utf8).write(to: sourceDir.appendingPathComponent("modrinth.index.json"))

        for (relPath, content) in overrides {
            let url = sourceDir.appendingPathComponent("overrides/\(relPath)")
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(content.utf8).write(to: url)
        }
        for (relPath, content) in clientOverrides {
            let url = sourceDir.appendingPathComponent("client-overrides/\(relPath)")
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(content.utf8).write(to: url)
        }

        try zipDirectory(sourceDir, to: outputURL)
    }

    private func zipDirectory(_ sourceDir: URL, to destinationURL: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = sourceDir
        process.arguments = ["-r", "-q", destinationURL.path, "."]
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
    }
}

private actor PipelinePackStore {
    private(set) var hasV2: Bool

    init(hasV2: Bool) {
        self.hasV2 = hasV2
    }

    func publishV2() {
        hasV2 = true
    }
}

private actor ModpackPipelineHTTPClient: HTTPClient {
    let store: PipelinePackStore
    let binaryRoutes: [String: Data]
    let v1SHA1: String
    let v1SHA512: String
    let v1Size: Int
    let v2SHA1: String
    let v2SHA512: String
    let v2Size: Int

    init(
        store: PipelinePackStore,
        binaryRoutes: [String: Data],
        v1SHA1: String,
        v1SHA512: String,
        v1Size: Int,
        v2SHA1: String,
        v2SHA512: String,
        v2Size: Int
    ) {
        self.store = store
        self.binaryRoutes = binaryRoutes
        self.v1SHA1 = v1SHA1
        self.v1SHA512 = v1SHA512
        self.v1Size = v1Size
        self.v2SHA1 = v2SHA1
        self.v2SHA512 = v2SHA512
        self.v2Size = v2Size
    }

    func data(for request: HTTPRequest) async throws -> HTTPResponse {
        let path = request.url.path
        if path.hasSuffix("/v2/search") {
            let body = """
            {
              "hits": [
                {
                  "project_id": "pack-opt",
                  "slug": "blocksmith-optimized",
                  "title": "Blocksmith Optimized",
                  "description": "Fast Fabric pack",
                  "author": "Blocksmith",
                  "downloads": 50000
                }
              ]
            }
            """.data(using: .utf8)!
            return HTTPResponse(statusCode: 200, data: body)
        }

        if path == "/v2/project/pack-opt/version" {
            let hasV2 = await store.hasV2
            var versions: [String] = []
            if hasV2 {
                versions.append("""
                {
                  "id": "mp-v2",
                  "name": "Blocksmith Optimized 2.0.0",
                  "version_number": "2.0.0",
                  "game_versions": ["1.21.4"],
                  "loaders": ["fabric"],
                  "date_published": "2025-02-01T12:00:00Z",
                  "files": [
                    {
                      "url": "https://cdn.test/pack-v2.mrpack",
                      "filename": "pack-v2.mrpack",
                      "primary": true,
                      "size": \(v2Size),
                      "hashes": { "sha1": "\(v2SHA1)", "sha512": "\(v2SHA512)" }
                    }
                  ]
                }
                """)
            }
            versions.append("""
            {
              "id": "mp-v1",
              "name": "Blocksmith Optimized 1.0.0",
              "version_number": "1.0.0",
              "game_versions": ["1.21.4"],
              "loaders": ["fabric"],
              "date_published": "2025-01-01T12:00:00Z",
              "files": [
                {
                  "url": "https://cdn.test/pack-v1.mrpack",
                  "filename": "pack-v1.mrpack",
                  "primary": true,
                  "size": \(v1Size),
                  "hashes": { "sha1": "\(v1SHA1)", "sha512": "\(v1SHA512)" }
                }
              ]
            }
            """)
            return HTTPResponse(statusCode: 200, data: Data("[\(versions.joined(separator: ","))]".utf8))
        }

        if let data = binaryRoutes[path] {
            return HTTPResponse(statusCode: 200, data: data)
        }

        return HTTPResponse(statusCode: 404, data: Data())
    }
}

private actor ExternalCFModpackFileHTTPClient: HTTPClient {
    func data(for request: HTTPRequest) async throws -> HTTPResponse {
        let body = """
        {
          "data": {
            "id": 888,
            "displayName": "OptOutMod.jar",
            "fileName": "OptOutMod.jar",
            "downloadUrl": null,
            "fileLength": 256
          }
        }
        """.data(using: .utf8)!
        return HTTPResponse(statusCode: 200, data: body)
    }
}

private struct PackPipelineSilentLogger: AppLogging {
    func debug(_ message: String, category: LogCategory) {}
    func info(_ message: String, category: LogCategory) {}
    func warning(_ message: String, category: LogCategory) {}
    func error(_ message: String, category: LogCategory) {}
}

private final class LockedProgressRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [ModpackInstallProgress] = []

    var snapshots: [ModpackInstallProgress] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func record(_ snapshot: ModpackInstallProgress) {
        lock.lock()
        storage.append(snapshot)
        lock.unlock()
    }
}
