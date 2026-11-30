import XCTest
@testable import BlocksmithDomain
@testable import BlocksmithApplication
@testable import BlocksmithInfrastructure

final class InstallationPipelineIntegrationTests: XCTestCase {
    private var tempRootURL: URL!
    private var paths: StoragePaths!

    override func setUp() {
        super.setUp()
        tempRootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("BlocksmithInstallIntegrationTests-\(UUID().uuidString)", isDirectory: true)
        paths = StoragePaths(rootURL: tempRootURL)
    }

    override func tearDown() {
        if let tempRootURL {
            try? FileManager.default.removeItem(at: tempRootURL)
        }
        super.tearDown()
    }

    func testFullSevenStageOfflineInstallationCommitsVerifiedArtifactsAndUsesCacheOnRetry() async throws {
        let fixtures = Self.makeOfflineFixtures()
        let httpClient = PipelineMockHTTPClient(routes: fixtures.routes)
        let coordinator = makeCoordinator(httpClient: httpClient)
        let instance = MinecraftInstance(name: "Integration 1.21.4", gameVersion: "1.21.4")

        var observedStages: [InstallationStage] = []
        var fileCompletedEvents: [DownloadBatchEvent] = []
        var resolvedProfile: ResolvedMinecraftVersion?

        for try await event in coordinator.install(instance: instance) {
            if observedStages.last != event.stage {
                observedStages.append(event.stage)
            }
            if let fileEvent = event.currentFileEvent, case .completed = fileEvent.state {
                fileCompletedEvents.append(fileEvent)
            }
            if let resolved = event.resolvedVersion {
                resolvedProfile = resolved
            }
        }

        // All 7 stages + .completed must appear in order (with downloading/verifying possibly interleaved).
        XCTAssertEqual(observedStages.first, .resolvingVersion)
        XCTAssertEqual(observedStages.last, .completed)
        XCTAssertTrue(observedStages.contains(.resolvingInheritance))
        XCTAssertTrue(observedStages.contains(.resolvingDependencies))
        XCTAssertTrue(observedStages.contains(.downloadingArtifacts))
        XCTAssertTrue(observedStages.contains(.verifyingIntegrity))
        XCTAssertTrue(observedStages.contains(.preparingInstance))
        XCTAssertTrue(observedStages.contains(.committingInstallation))

        // Client JAR + 1 ARM64 library + 2 asset objects = 4 artifacts; linux-only library excluded.
        XCTAssertEqual(fileCompletedEvents.count, 4)
        XCTAssertTrue(fileCompletedEvents.allSatisfy {
            if case .completed(let cacheHit) = $0.state { !cacheHit } else { false }
        })

        let profile = try XCTUnwrap(resolvedProfile)
        XCTAssertEqual(profile.id, "1.21.4")
        XCTAssertEqual(profile.libraries.count, 1)
        XCTAssertEqual(profile.libraries.first?.coordinate.artifact, "arm-lib")

        // Verify committed filesystem layout.
        let maintenance = StorageMaintenance(paths: paths, logger: PipelineSilentLogger())
        let clientPath = maintenance.clientJARURL(versionID: "1.21.4")
        let armLibPath = maintenance.libraryURL(relativePath: "com/example/arm-lib/1.0.0/arm-lib-1.0.0.jar")
        let linuxLibPath = maintenance.libraryURL(relativePath: "com/example/linux-only/1.0.0/linux-only-1.0.0.jar")
        let asset1Path = maintenance.assetObjectURL(
            relativeObjectPath: "\(String(fixtures.asset1SHA1.prefix(2)))/\(fixtures.asset1SHA1)"
        )
        let asset2Path = maintenance.assetObjectURL(
            relativeObjectPath: "\(String(fixtures.asset2SHA1.prefix(2)))/\(fixtures.asset2SHA1)"
        )

        XCTAssertEqual(try Data(contentsOf: clientPath), fixtures.clientData)
        XCTAssertEqual(try Data(contentsOf: armLibPath), fixtures.armLibData)
        XCTAssertFalse(FileManager.default.fileExists(atPath: linuxLibPath.path))
        XCTAssertEqual(try Data(contentsOf: asset1Path), fixtures.asset1Data)
        XCTAssertEqual(try Data(contentsOf: asset2Path), fixtures.asset2Data)

        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.instanceConfigURL(for: instance.id).path))

        let resolvedURL = maintenance.instanceResolvedProfileURL(instanceID: instance.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: resolvedURL.path))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let snapshot = try decoder.decode(ResolvedMinecraftVersionSnapshot.self, from: try Data(contentsOf: resolvedURL))
        XCTAssertEqual(snapshot.versionID, "1.21.4")
        XCTAssertEqual(snapshot.libraryRelativePaths, ["com/example/arm-lib/1.0.0/arm-lib-1.0.0.jar"])

        XCTAssertTrue(try stagingContents().isEmpty)

        // Second install on same instance must short-circuit all 4 verified artifacts from cache.
        let requestCountAfterFirst = await httpClient.totalRequestCount()
        var secondCompletedEvents: [DownloadBatchEvent] = []
        for try await event in coordinator.install(instance: instance) {
            if let fileEvent = event.currentFileEvent, case .completed = fileEvent.state {
                secondCompletedEvents.append(fileEvent)
            }
        }

        XCTAssertEqual(secondCompletedEvents.count, 4)
        XCTAssertTrue(secondCompletedEvents.allSatisfy {
            if case .completed(let cacheHit) = $0.state { cacheHit } else { false }
        })
        let requestCountAfterSecond = await httpClient.totalRequestCount()
        XCTAssertEqual(requestCountAfterSecond, requestCountAfterFirst)
    }

    func testInterruptedInstallCleansUpStagingAndResumesFromVerifiedCache() async throws {
        let fixtures = Self.makeOfflineFixtures()
        let settingsRepository = FileSettingsRepository(paths: paths)
        var settings = LauncherSettings.default
        settings.maxConcurrentDownloads = 1
        try await settingsRepository.saveSettings(settings)

        let httpClient = PipelineMockHTTPClient(
            routes: fixtures.routes,
            delayNanosecondsByURL: [fixtures.armLibURL: 250_000_000]
        )
        let coordinator = makeCoordinator(httpClient: httpClient, settingsRepository: settingsRepository)
        let instance = MinecraftInstance(name: "Interrupted 1.21.4", gameVersion: "1.21.4")

        let installTask = Task<Void, Error> {
            for try await event in coordinator.install(instance: instance) {
                if let fileEvent = event.currentFileEvent,
                   fileEvent.title == "1.21.4.jar",
                   case .completed = fileEvent.state {
                    // Client JAR is downloaded and verified; wait briefly for arm-lib request to begin then break.
                    try? await Task.sleep(nanoseconds: 30_000_000)
                    break
                }
            }
        }

        try await installTask.value
        try await Task.sleep(nanoseconds: 60_000_000)

        let maintenance = StorageMaintenance(paths: paths, logger: PipelineSilentLogger())
        XCTAssertTrue(FileManager.default.fileExists(atPath: maintenance.clientJARURL(versionID: "1.21.4").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: maintenance.instanceResolvedProfileURL(instanceID: instance.id).path))
        XCTAssertTrue(try stagingContents().isEmpty)

        // Fresh install without delay must reuse verified client JAR and finish cleanly.
        await httpClient.clearDelays()
        let clientRequestsBeforeResume = await httpClient.requestCount(for: fixtures.clientURL)
        var resumedCacheHits = 0
        for try await event in coordinator.install(instance: instance) {
            if let fileEvent = event.currentFileEvent,
               case .completed(let wasCacheHit) = fileEvent.state,
               wasCacheHit {
                resumedCacheHits += 1
            }
        }

        let clientRequestsAfterResume = await httpClient.requestCount(for: fixtures.clientURL)
        XCTAssertEqual(clientRequestsAfterResume, clientRequestsBeforeResume)
        XCTAssertEqual(resumedCacheHits, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: maintenance.instanceResolvedProfileURL(instanceID: instance.id).path))
        XCTAssertTrue(try stagingContents().isEmpty)
    }

    // MARK: - Helpers

    private func makeCoordinator(
        httpClient: PipelineMockHTTPClient,
        settingsRepository: FileSettingsRepository? = nil
    ) -> InstallationCoordinator {
        let logger = PipelineSilentLogger()
        let mojangClient = MojangAPIClient(httpClient: httpClient, paths: paths, logger: logger)
        let versionResolver = MinecraftVersionResolutionCoordinator(metadataProvider: mojangClient, logger: logger)
        let downloader = DownloadEngine(
            httpClient: httpClient,
            paths: paths,
            logger: logger,
            baseRetryDelayNanoseconds: 1_000_000
        )
        let maintenance = StorageMaintenance(paths: paths, logger: logger)

        return InstallationCoordinator(
            versionResolver: versionResolver,
            downloader: downloader,
            instanceRepository: FileInstanceRepository(paths: paths),
            settingsRepository: settingsRepository ?? FileSettingsRepository(paths: paths),
            artifactPaths: maintenance,
            stagingManager: maintenance,
            logger: logger
        )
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

    private struct OfflineFixtures {
        let routes: [URL: HTTPResponse]
        let clientURL: URL
        let clientData: Data
        let armLibURL: URL
        let armLibData: Data
        let asset1Data: Data
        let asset1SHA1: String
        let asset2Data: Data
        let asset2SHA1: String
    }

    private static func makeOfflineFixtures() -> OfflineFixtures {
        let clientData = Data("client-jar-payload".utf8)
        let clientSHA1 = SHA1Digest.hex(of: clientData)
        let clientURL = URL(string: "https://example.test/1.21.4/client.jar")!

        let armLibData = Data("arm64-library-payload".utf8)
        let armLibSHA1 = SHA1Digest.hex(of: armLibData)
        let armLibURL = URL(string: "https://example.test/libraries/arm-lib-1.0.0.jar")!

        let linuxLibData = Data("linux-library-payload".utf8)
        let linuxLibSHA1 = SHA1Digest.hex(of: linuxLibData)
        let linuxLibURL = URL(string: "https://example.test/libraries/linux-only-1.0.0.jar")!

        let asset1Data = Data(#"{"menu.play":"Play"}"#.utf8)
        let asset1SHA1 = SHA1Digest.hex(of: asset1Data)
        let asset1URL = URL(string: "https://resources.download.minecraft.net/\(asset1SHA1.prefix(2))/\(asset1SHA1)")!

        let asset2Data = Data("ogg-audio-payload".utf8)
        let asset2SHA1 = SHA1Digest.hex(of: asset2Data)
        let asset2URL = URL(string: "https://resources.download.minecraft.net/\(asset2SHA1.prefix(2))/\(asset2SHA1)")!

        let assetIndexData = """
        {
          "objects": {
            "minecraft/lang/en_us.json": {
              "hash": "\(asset1SHA1)",
              "size": \(asset1Data.count)
            },
            "minecraft/sounds/click.ogg": {
              "hash": "\(asset2SHA1)",
              "size": \(asset2Data.count)
            }
          }
        }
        """.data(using: .utf8)!
        let assetIndexSHA1 = SHA1Digest.hex(of: assetIndexData)
        let assetIndexURL = URL(string: "https://example.test/indexes/19.json")!

        let versionData = """
        {
          "id": "1.21.4",
          "type": "release",
          "mainClass": "net.minecraft.client.main.Main",
          "javaVersion": {
            "component": "java-runtime-delta",
            "majorVersion": 21
          },
          "assetIndex": {
            "id": "19",
            "sha1": "\(assetIndexSHA1)",
            "size": \(assetIndexData.count),
            "totalSize": \(asset1Data.count + asset2Data.count),
            "url": "\(assetIndexURL.absoluteString)"
          },
          "assets": "19",
          "downloads": {
            "client": {
              "sha1": "\(clientSHA1)",
              "size": \(clientData.count),
              "url": "\(clientURL.absoluteString)"
            }
          },
          "libraries": [
            {
              "name": "com.example:arm-lib:1.0.0",
              "downloads": {
                "artifact": {
                  "path": "com/example/arm-lib/1.0.0/arm-lib-1.0.0.jar",
                  "sha1": "\(armLibSHA1)",
                  "size": \(armLibData.count),
                  "url": "\(armLibURL.absoluteString)"
                }
              }
            },
            {
              "name": "com.example:linux-only:1.0.0",
              "rules": [
                {
                  "action": "allow",
                  "os": { "name": "linux" }
                }
              ],
              "downloads": {
                "artifact": {
                  "path": "com/example/linux-only/1.0.0/linux-only-1.0.0.jar",
                  "sha1": "\(linuxLibSHA1)",
                  "size": \(linuxLibData.count),
                  "url": "\(linuxLibURL.absoluteString)"
                }
              }
            }
          ]
        }
        """.data(using: .utf8)!
        let versionSHA1 = SHA1Digest.hex(of: versionData)
        let versionURL = URL(string: "https://example.test/versions/1.21.4.json")!

        let manifestData = """
        {
          "latest": { "release": "1.21.4", "snapshot": "1.21.4" },
          "versions": [
            {
              "id": "1.21.4",
              "type": "release",
              "url": "\(versionURL.absoluteString)",
              "time": "2024-12-03T10:12:57+00:00",
              "releaseTime": "2024-12-03T10:12:57+00:00",
              "sha1": "\(versionSHA1)"
            }
          ]
        }
        """.data(using: .utf8)!

        return OfflineFixtures(
            routes: [
                MojangAPIClient.defaultManifestURL: HTTPResponse(statusCode: 200, data: manifestData),
                versionURL: HTTPResponse(statusCode: 200, data: versionData),
                assetIndexURL: HTTPResponse(statusCode: 200, data: assetIndexData),
                clientURL: HTTPResponse(statusCode: 200, data: clientData),
                armLibURL: HTTPResponse(statusCode: 200, data: armLibData),
                linuxLibURL: HTTPResponse(statusCode: 200, data: linuxLibData),
                asset1URL: HTTPResponse(statusCode: 200, data: asset1Data),
                asset2URL: HTTPResponse(statusCode: 200, data: asset2Data),
            ],
            clientURL: clientURL,
            clientData: clientData,
            armLibURL: armLibURL,
            armLibData: armLibData,
            asset1Data: asset1Data,
            asset1SHA1: asset1SHA1,
            asset2Data: asset2Data,
            asset2SHA1: asset2SHA1
        )
    }
}

private actor PipelineMockHTTPClient: HTTPClient {
    private let routes: [URL: HTTPResponse]
    private var delayNanosecondsByURL: [URL: UInt64]
    private var countsByURL: [URL: Int] = [:]
    private var totalCount: Int = 0

    init(
        routes: [URL: HTTPResponse],
        delayNanosecondsByURL: [URL: UInt64] = [:]
    ) {
        self.routes = routes
        self.delayNanosecondsByURL = delayNanosecondsByURL
    }

    func clearDelays() {
        delayNanosecondsByURL.removeAll()
    }

    func data(for request: HTTPRequest) async throws -> HTTPResponse {
        countsByURL[request.url, default: 0] += 1
        totalCount += 1

        if let delay = delayNanosecondsByURL[request.url], delay > 0 {
            try await Task.sleep(nanoseconds: delay)
        }
        try Task.checkCancellation()

        if let response = routes[request.url] {
            return response
        }
        return HTTPResponse(statusCode: 404, data: Data())
    }

    func requestCount(for url: URL) -> Int {
        countsByURL[url] ?? 0
    }

    func totalRequestCount() -> Int {
        totalCount
    }
}

private struct PipelineSilentLogger: AppLogging, Sendable {
    func debug(_ message: String, category: LogCategory) {}
    func info(_ message: String, category: LogCategory) {}
    func warning(_ message: String, category: LogCategory) {}
    func error(_ message: String, category: LogCategory) {}
}
