import XCTest
@testable import BlocksmithInfrastructure
@testable import BlocksmithDomain

final class ModpackArchiveAndProvidersTests: XCTestCase {
    private var tempRootURL: URL!
    private var paths: StoragePaths!

    override func setUp() {
        super.setUp()
        tempRootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("BlocksmithModpackInfraTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempRootURL, withIntermediateDirectories: true)
        paths = StoragePaths(rootURL: tempRootURL)
    }

    override func tearDown() {
        if let tempRootURL {
            try? FileManager.default.removeItem(at: tempRootURL)
        }
        super.tearDown()
    }

    // MARK: - Archive Formats & Overrides

    func testInspectModrinthMrpackFiltersUnsupportedClientAndAppliesOverridesPrecedence() async throws {
        let packRoot = tempRootURL.appendingPathComponent("mrpack-src", isDirectory: true)
        try FileManager.default.createDirectory(at: packRoot.appendingPathComponent("overrides/config"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: packRoot.appendingPathComponent("client-overrides/config"), withIntermediateDirectories: true)

        let mrpackIndex = """
        {
          "formatVersion": 1,
          "game": "minecraft",
          "versionId": "2.4.0",
          "name": "Fabulously Tuned",
          "files": [
            {
              "path": "mods/sodium.jar",
              "hashes": { "sha1": "1111", "sha512": "aaaa" },
              "env": { "client": "required", "server": "unsupported" },
              "downloads": ["https://cdn.modrinth.com/data/AANobbMI/versions/1.0/sodium.jar"],
              "fileSize": 1024
            },
            {
              "path": "mods/server-only.jar",
              "hashes": { "sha1": "2222", "sha512": "bbbb" },
              "env": { "client": "unsupported", "server": "required" },
              "downloads": ["https://cdn.modrinth.com/data/server/versions/1.0/server-only.jar"],
              "fileSize": 512
            }
          ],
          "dependencies": {
            "minecraft": "1.21.4",
            "fabric-loader": "0.16.10"
          }
        }
        """
        try Data(mrpackIndex.utf8).write(to: packRoot.appendingPathComponent("modrinth.index.json"))
        try Data("from-overrides".utf8).write(to: packRoot.appendingPathComponent("overrides/config/settings.txt"))
        try Data("from-client-overrides".utf8).write(to: packRoot.appendingPathComponent("client-overrides/config/settings.txt"))

        let mrpackURL = tempRootURL.appendingPathComponent("tuned.mrpack")
        try zipDirectoryContents(packRoot, to: mrpackURL)

        let processor = ModpackArchiveProcessor(paths: paths, logger: ModpackInfraSilentLogger())
        let staging = try await processor.createStagingDirectory(prefix: "test-mrpack")
        let parsed = try await processor.inspectAndExtractArchive(at: mrpackURL, into: staging)

        XCTAssertEqual(parsed.format, .modrinthMrpack)
        XCTAssertEqual(parsed.name, "Fabulously Tuned")
        XCTAssertEqual(parsed.versionName, "2.4.0")
        XCTAssertEqual(parsed.gameVersion, "1.21.4")
        XCTAssertEqual(parsed.loader, LoaderConfiguration(type: .fabric, version: "0.16.10"))
        XCTAssertEqual(parsed.files.map(\.relativePath), ["mods/sodium.jar"])

        let gameDir = tempRootURL.appendingPathComponent("game", isDirectory: true)
        let applied = try await processor.applyOverrides(
            from: staging,
            overrideDirectories: parsed.overrideRootDirectories,
            into: gameDir
        )
        XCTAssertEqual(applied.map(\.relativePath), ["config/settings.txt"])
        XCTAssertEqual(
            try String(contentsOf: gameDir.appendingPathComponent("config/settings.txt"), encoding: .utf8),
            "from-client-overrides"
        )
    }

    func testInspectCurseForgeAndWrappedPrismArchives() async throws {
        // 1. CurseForge manifest.json
        let cfRoot = tempRootURL.appendingPathComponent("cf-src", isDirectory: true)
        try FileManager.default.createDirectory(at: cfRoot.appendingPathComponent("overrides/config"), withIntermediateDirectories: true)
        let cfManifest = """
        {
          "minecraft": {
            "version": "1.21.1",
            "modLoaders": [{ "id": "neoforge-21.1.90", "primary": true }],
            "recommendedRam": 6144
          },
          "manifestType": "minecraftModpack",
          "manifestVersion": 1,
          "name": "NeoTech Pack",
          "version": "1.3.0",
          "author": "BlocksmithTeam",
          "files": [
            { "projectID": 238222, "fileID": 555111, "required": true }
          ],
          "overrides": "overrides"
        }
        """
        try Data(cfManifest.utf8).write(to: cfRoot.appendingPathComponent("manifest.json"))
        try Data("cf-config=1".utf8).write(to: cfRoot.appendingPathComponent("overrides/config/neotech.cfg"))

        let cfZipURL = tempRootURL.appendingPathComponent("neotech-cf.zip")
        try zipDirectoryContents(cfRoot, to: cfZipURL)

        let processor = ModpackArchiveProcessor(paths: paths, logger: ModpackInfraSilentLogger())
        let cfStaging = try await processor.createStagingDirectory(prefix: "test-cf")
        let parsedCF = try await processor.inspectAndExtractArchive(at: cfZipURL, into: cfStaging)

        XCTAssertEqual(parsedCF.format, .curseForgeZip)
        XCTAssertEqual(parsedCF.name, "NeoTech Pack")
        XCTAssertEqual(parsedCF.gameVersion, "1.21.1")
        XCTAssertEqual(parsedCF.loader, LoaderConfiguration(type: .neoforge, version: "21.1.90"))
        XCTAssertEqual(parsedCF.recommendedMemoryMB, 6144)
        XCTAssertEqual(parsedCF.files.first?.curseForgeProjectID, 238222)
        XCTAssertEqual(parsedCF.files.first?.curseForgeFileID, 555111)

        // 2. Wrapped Prism / MultiMC archive
        let prismOuter = tempRootURL.appendingPathComponent("prism-src", isDirectory: true)
        let prismInner = prismOuter.appendingPathComponent("PrismPackWrapper/.minecraft/config", isDirectory: true)
        try FileManager.default.createDirectory(at: prismInner, withIntermediateDirectories: true)

        let cfgText = """
        InstanceType=OneSix
        name=Prism Survival
        MaxMemAlloc=5120
        JvmArgs=-XX:+UseG1GC -XX:+UnlockExperimentalVMOptions
        """
        let mmcPack = """
        {
          "formatVersion": 1,
          "components": [
            { "uid": "net.minecraft", "version": "1.21.4" },
            { "uid": "net.fabricmc.fabric-loader", "version": "0.16.9" }
          ]
        }
        """
        let wrapperRoot = prismOuter.appendingPathComponent("PrismPackWrapper", isDirectory: true)
        try Data(cfgText.utf8).write(to: wrapperRoot.appendingPathComponent("instance.cfg"))
        try Data(mmcPack.utf8).write(to: wrapperRoot.appendingPathComponent("mmc-pack.json"))
        try Data("fov:90".utf8).write(to: wrapperRoot.appendingPathComponent(".minecraft/config/options.txt"))

        let prismZipURL = tempRootURL.appendingPathComponent("prism.zip")
        try zipDirectoryContents(prismOuter, to: prismZipURL)

        let prismStaging = try await processor.createStagingDirectory(prefix: "test-prism")
        let parsedPrism = try await processor.inspectAndExtractArchive(at: prismZipURL, into: prismStaging)

        XCTAssertEqual(parsedPrism.format, .prismMultiMC)
        XCTAssertEqual(parsedPrism.name, "Prism Survival")
        XCTAssertEqual(parsedPrism.gameVersion, "1.21.4")
        XCTAssertEqual(parsedPrism.loader, LoaderConfiguration(type: .fabric, version: "0.16.9"))
        XCTAssertEqual(parsedPrism.recommendedMemoryMB, 5120)
        XCTAssertEqual(parsedPrism.jvmArguments, ["-XX:+UseG1GC", "-XX:+UnlockExperimentalVMOptions"])

        let prismGameDir = tempRootURL.appendingPathComponent("prism-game", isDirectory: true)
        let prismOverrides = try await processor.applyOverrides(
            from: prismStaging,
            overrideDirectories: parsedPrism.overrideRootDirectories,
            into: prismGameDir
        )
        XCTAssertEqual(prismOverrides.map(\.relativePath), ["config/options.txt"])
    }

    // MARK: - Zip-Slip & Symlink Security

    func testSecurityRejectsZipSlipEntrySymlinkEntryAndMaliciousMrpackManifestPath() async throws {
        let processor = ModpackArchiveProcessor(paths: paths, logger: ModpackInfraSilentLogger())

        // 1. Raw ZIP with "../escape.txt"
        let slipZipURL = tempRootURL.appendingPathComponent("zip-slip.zip")
        try runPython(script: """
        import zipfile
        with zipfile.ZipFile(r'\(slipZipURL.path)', 'w') as zf:
            zf.writestr('../escape.txt', 'pwned')
        """)

        let slipStaging = try await processor.createStagingDirectory(prefix: "slip")
        do {
            _ = try await processor.inspectAndExtractArchive(at: slipZipURL, into: slipStaging)
            XCTFail("Expected unsafeArchiveEntry error for ../escape.txt")
        } catch let error as ModpackError {
            guard case .unsafeArchiveEntry = error else {
                XCTFail("Unexpected ModpackError: \(error)")
                return
            }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.stagingDirectory.appendingPathComponent("escape.txt").path))

        // 2. Raw ZIP with symlink entry
        let symlinkZipURL = tempRootURL.appendingPathComponent("symlink.zip")
        try runPython(script: """
        import zipfile, stat
        with zipfile.ZipFile(r'\(symlinkZipURL.path)', 'w') as zf:
            info = zipfile.ZipInfo('overrides/evil-link')
            info.create_system = 3
            info.external_attr = (stat.S_IFLNK | 0o777) << 16
            zf.writestr(info, '/etc/passwd')
        """)

        let symStaging = try await processor.createStagingDirectory(prefix: "symlink")
        do {
            _ = try await processor.inspectAndExtractArchive(at: symlinkZipURL, into: symStaging)
            XCTFail("Expected unsafeArchiveEntry error for symlink")
        } catch let error as ModpackError {
            guard case .unsafeArchiveEntry = error else {
                XCTFail("Unexpected ModpackError: \(error)")
                return
            }
        }

        // 3. Valid ZIP structure whose modrinth.index.json tries path traversal in files[].path
        let evilIndexDir = tempRootURL.appendingPathComponent("evil-index-src", isDirectory: true)
        try FileManager.default.createDirectory(at: evilIndexDir, withIntermediateDirectories: true)
        let evilJSON = """
        {
          "formatVersion": 1,
          "game": "minecraft",
          "versionId": "1.0.0",
          "name": "Evil Pack",
          "files": [
            {
              "path": "../../outside.jar",
              "hashes": { "sha1": "1111" },
              "downloads": ["https://cdn.example.test/outside.jar"]
            }
          ],
          "dependencies": { "minecraft": "1.21.4" }
        }
        """
        try Data(evilJSON.utf8).write(to: evilIndexDir.appendingPathComponent("modrinth.index.json"))
        let evilMrpackURL = tempRootURL.appendingPathComponent("evil-manifest.mrpack")
        try zipDirectoryContents(evilIndexDir, to: evilMrpackURL)

        let evilStaging = try await processor.createStagingDirectory(prefix: "evil-manifest")
        do {
            _ = try await processor.inspectAndExtractArchive(at: evilMrpackURL, into: evilStaging)
            XCTFail("Expected unsafeArchiveEntry error for ../../outside.jar")
        } catch let error as ModpackError {
            guard case .unsafeArchiveEntry(let badPath) = error else {
                XCTFail("Unexpected ModpackError: \(error)")
                return
            }
            XCTAssertEqual(badPath, "../../outside.jar")
        }
    }

    func testMrpackRejectsDownloadsFromDisallowedHostsOrInsecureSchemes() async throws {
        let processor = ModpackArchiveProcessor(paths: paths, logger: ModpackInfraSilentLogger())

        let rejectedURLs = [
            "https://evil.example.com/mod.jar",
            "http://cdn.modrinth.com/data/x/mod.jar",
            "file:///etc/passwd",
            "https://user:secret@cdn.modrinth.com/data/x/mod.jar",
            "https://cdn.modrinth.com:8443/data/x/mod.jar",
        ]
        for downloadURL in rejectedURLs {
            let mrpackURL = try makeSingleFileMrpack(
                named: "host-\(UUID().uuidString)",
                hashesJSON: #"{ "sha1": "da39a3ee5e6b4b0d3255bfef95601890afd80709" }"#,
                downloadsJSON: "[\"\(downloadURL)\"]"
            )
            let staging = try await processor.createStagingDirectory(prefix: "host-check")
            do {
                _ = try await processor.inspectAndExtractArchive(at: mrpackURL, into: staging)
                XCTFail("Expected \(downloadURL) to be rejected")
            } catch ModpackError.invalidManifest(let format, let reason) {
                XCTAssertEqual(format, .modrinthMrpack)
                XCTAssertTrue(reason.contains("allowed host"), reason)
            }
        }
    }

    func testMrpackDropsDisallowedMirrorsButKeepsAllowedOnes() async throws {
        let processor = ModpackArchiveProcessor(paths: paths, logger: ModpackInfraSilentLogger())
        let mrpackURL = try makeSingleFileMrpack(
            named: "mixed-mirrors",
            hashesJSON: #"{ "sha1": "da39a3ee5e6b4b0d3255bfef95601890afd80709" }"#,
            downloadsJSON: #"["https://evil.example.com/mod.jar", "https://GitHub.com:443/owner/repo/releases/download/v1/mod.jar"]"#
        )
        let staging = try await processor.createStagingDirectory(prefix: "mixed-mirrors")
        let parsed = try await processor.inspectAndExtractArchive(at: mrpackURL, into: staging)

        XCTAssertEqual(
            parsed.files.first?.downloads.map(\.absoluteString),
            ["https://GitHub.com:443/owner/repo/releases/download/v1/mod.jar"]
        )
    }

    func testMrpackRejectsFilesWithoutHashes() async throws {
        let processor = ModpackArchiveProcessor(paths: paths, logger: ModpackInfraSilentLogger())
        let mrpackURL = try makeSingleFileMrpack(
            named: "no-hashes",
            hashesJSON: "{}",
            downloadsJSON: #"["https://cdn.modrinth.com/data/x/mod.jar"]"#
        )
        let staging = try await processor.createStagingDirectory(prefix: "no-hashes")

        do {
            _ = try await processor.inspectAndExtractArchive(at: mrpackURL, into: staging)
            XCTFail("Expected a manifest without hashes to be rejected")
        } catch ModpackError.invalidManifest(_, let reason) {
            XCTAssertTrue(reason.contains("sha1 or sha512"), reason)
        }
    }

    private func makeSingleFileMrpack(named name: String, hashesJSON: String, downloadsJSON: String) throws -> URL {
        let sourceDir = tempRootURL.appendingPathComponent("\(name)-src", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
        let index = """
        {
          "formatVersion": 1,
          "game": "minecraft",
          "versionId": "1.0.0",
          "name": "\(name)",
          "files": [
            { "path": "mods/mod.jar", "hashes": \(hashesJSON), "downloads": \(downloadsJSON) }
          ],
          "dependencies": { "minecraft": "1.21.4" }
        }
        """
        try Data(index.utf8).write(to: sourceDir.appendingPathComponent("modrinth.index.json"))
        let mrpackURL = tempRootURL.appendingPathComponent("\(name).mrpack")
        try zipDirectoryContents(sourceDir, to: mrpackURL)
        return mrpackURL
    }

    // MARK: - Providers & Export Round-Trip

    func testModrinthAndCurseForgeModpackProvidersAndMrpackExportRoundTrip() async throws {
        let mrpackBytes = Data("mock-mrpack-zip-payload".utf8)
        let mrpackSHA1 = SHA1Digest.hex(of: mrpackBytes)
        let mrpackSHA512 = SHA512Digest.hex(of: mrpackBytes)

        let modrinthSearchJSON = """
        {
          "hits": [
            {
              "project_id": "1KVo5zza",
              "slug": "fabulously-optimized",
              "title": "Fabulously Optimized",
              "description": "Fast OptiFine replacement pack",
              "author": "robotkoer",
              "downloads": 9000000
            }
          ]
        }
        """.data(using: .utf8)!

        let modrinthVersionsJSON = """
        [
          {
            "id": "mp-ver-1",
            "name": "FO 6.2.0",
            "version_number": "6.2.0",
            "game_versions": ["1.21.4"],
            "loaders": ["fabric"],
            "date_published": "2025-02-01T12:00:00Z",
            "files": [
              {
                "url": "https://cdn.modrinth.test/FO-6.2.0.mrpack",
                "filename": "FO-6.2.0.mrpack",
                "primary": true,
                "size": \(mrpackBytes.count),
                "hashes": { "sha1": "\(mrpackSHA1)", "sha512": "\(mrpackSHA512)" }
              }
            ]
          }
        ]
        """.data(using: .utf8)!

        let modrinthHTTP = ModpackMockHTTPClient { request in
            if request.url.path.hasSuffix("/search") {
                return HTTPResponse(statusCode: 200, data: modrinthSearchJSON)
            }
            if request.url.path.hasSuffix("/version") {
                return HTTPResponse(statusCode: 200, data: modrinthVersionsJSON)
            }
            return HTTPResponse(statusCode: 200, data: mrpackBytes)
        }
        let downloader = DownloadEngine(httpClient: modrinthHTTP, paths: paths, logger: ModpackInfraSilentLogger())
        let modrinthProvider = ModrinthModpackProvider(
            httpClient: modrinthHTTP,
            downloader: downloader,
            paths: paths,
            logger: ModpackInfraSilentLogger()
        )

        let hits = try await modrinthProvider.search(query: "fabulously")
        XCTAssertEqual(hits.count, 1)
        XCTAssertEqual(hits[0].title, "Fabulously Optimized")

        let searchReq = await modrinthHTTP.capturedRequests[0]
        let facets = URLComponents(url: searchReq.url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "facets" })?.value ?? ""
        XCTAssertTrue(facets.contains("project_type:modpack"))

        let versions = try await modrinthProvider.getVersions(for: hits[0])
        XCTAssertEqual(versions.count, 1)
        let downloadedArchive = try await modrinthProvider.download(versions[0])
        XCTAssertEqual(try Data(contentsOf: downloadedArchive), mrpackBytes)

        // CurseForge API key check, classId=4471, and external download opt-out
        let cfUnconfigured = CurseForgeModpackProvider(
            httpClient: modrinthHTTP,
            downloader: downloader,
            paths: paths,
            configuration: CurseForgeConfiguration(apiKey: ""),
            logger: ModpackInfraSilentLogger()
        )
        do {
            _ = try await cfUnconfigured.search(query: "allthemods")
            XCTFail("Expected curseForgeAPIKeyMissing")
        } catch let error as ModpackError {
            XCTAssertEqual(error, .curseForgeAPIKeyMissing)
        }

        let cfSearchJSON = """
        {
          "data": [
            {
              "id": 90001,
              "name": "All the Mods",
              "slug": "all-the-mods",
              "summary": "Kitchen sink pack",
              "downloadCount": 1200000,
              "authors": [{ "name": "ATMTeam" }]
            }
          ]
        }
        """.data(using: .utf8)!
        let cfFilesJSON = """
        {
          "data": [
            {
              "id": 777,
              "displayName": "ATM-1.0.zip",
              "fileName": "ATM-1.0.zip",
              "downloadUrl": null,
              "fileLength": 2048
            }
          ]
        }
        """.data(using: .utf8)!

        let cfHTTP = ModpackMockHTTPClient { request in
            if request.url.path.hasSuffix("/mods/search") {
                return HTTPResponse(statusCode: 200, data: cfSearchJSON)
            }
            return HTTPResponse(statusCode: 200, data: cfFilesJSON)
        }
        let cfProvider = CurseForgeModpackProvider(
            httpClient: cfHTTP,
            downloader: downloader,
            paths: paths,
            configuration: CurseForgeConfiguration(apiKey: "cf-pack-key"),
            logger: ModpackInfraSilentLogger()
        )

        let cfHits = try await cfProvider.search(query: "atm")
        XCTAssertEqual(cfHits.first?.projectID, "90001")
        let cfReq = await cfHTTP.capturedRequests[0]
        XCTAssertEqual(cfReq.headers["x-api-key"], "cf-pack-key")
        let classID = URLComponents(url: cfReq.url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "classId" })?.value
        XCTAssertEqual(classID, "4471")

        let cfVersions = try await cfProvider.getVersions(for: cfHits[0])
        do {
            _ = try await cfProvider.download(cfVersions[0])
            XCTFail("Expected externalDownloadRequired")
        } catch let error as ModpackError {
            guard case .externalDownloadRequired = error else {
                XCTFail("Unexpected ModpackError: \(error)")
                return
            }
        }

        // .mrpack Export Round-Trip
        let instance = MinecraftInstance(
            name: "Exportable Fabric",
            gameVersion: "1.21.4",
            loader: LoaderConfiguration(type: .fabric, version: "0.16.10")
        )
        let gameDir = paths.gameDirectoryURL(for: instance)
        try FileManager.default.createDirectory(at: gameDir.appendingPathComponent("mods"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: gameDir.appendingPathComponent("saves/World1"), withIntermediateDirectories: true)
        try Data("jar-bytes".utf8).write(to: gameDir.appendingPathComponent("mods/sodium.jar"))
        try Data("world-bytes".utf8).write(to: gameDir.appendingPathComponent("saves/World1/level.dat"))

        let exportURL = tempRootURL.appendingPathComponent("exported-pack.mrpack")
        let processor = ModpackArchiveProcessor(paths: paths, logger: ModpackInfraSilentLogger())
        _ = try await processor.exportMrpack(
            instance: instance,
            gameDirectory: gameDir,
            installedManifest: .empty,
            to: exportURL
        )

        let verifyStaging = try await processor.createStagingDirectory(prefix: "verify-export")
        let reParsed = try await processor.inspectAndExtractArchive(at: exportURL, into: verifyStaging)
        XCTAssertEqual(reParsed.format, .modrinthMrpack)
        XCTAssertEqual(reParsed.name, "Exportable Fabric")
        XCTAssertEqual(reParsed.gameVersion, "1.21.4")
        XCTAssertEqual(reParsed.loader, LoaderConfiguration(type: .fabric, version: "0.16.10"))

        let verifiedGameDir = tempRootURL.appendingPathComponent("verified-export-game", isDirectory: true)
        let exportedOverrides = try await processor.applyOverrides(
            from: verifyStaging,
            overrideDirectories: reParsed.overrideRootDirectories,
            into: verifiedGameDir
        )
        XCTAssertEqual(exportedOverrides.map(\.relativePath), ["mods/sodium.jar"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: verifiedGameDir.appendingPathComponent("saves/World1/level.dat").path))
    }

    // MARK: - Helpers

    private func zipDirectoryContents(_ sourceDir: URL, to destinationZipURL: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = sourceDir
        process.arguments = ["-r", "-q", destinationZipURL.path, "."]
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "zip failed creating \(destinationZipURL.lastPathComponent)")
    }

    private func runPython(script: String) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = ["-c", script]
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "python3 fixture generator failed")
    }
}

private actor ModpackMockHTTPClient: HTTPClient {
    private let handler: @Sendable (HTTPRequest) throws -> HTTPResponse
    private(set) var capturedRequests: [HTTPRequest] = []

    init(handler: @escaping @Sendable (HTTPRequest) throws -> HTTPResponse) {
        self.handler = handler
    }

    func data(for request: HTTPRequest) async throws -> HTTPResponse {
        capturedRequests.append(request)
        return try handler(request)
    }
}

private struct ModpackInfraSilentLogger: AppLogging {
    func debug(_ message: String, category: LogCategory) {}
    func info(_ message: String, category: LogCategory) {}
    func warning(_ message: String, category: LogCategory) {}
    func error(_ message: String, category: LogCategory) {}
}
