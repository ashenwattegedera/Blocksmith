import XCTest
@testable import BlocksmithDomain
@testable import BlocksmithApplication
@testable import BlocksmithInfrastructure

final class ModManagementIntegrationTests: XCTestCase {
    private var tempRootURL: URL!
    private var paths: StoragePaths!

    override func setUp() {
        super.setUp()
        tempRootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("BlocksmithModIntegrationTests-\(UUID().uuidString)", isDirectory: true)
        paths = StoragePaths(rootURL: tempRootURL)
    }

    override func tearDown() {
        if let tempRootURL {
            try? FileManager.default.removeItem(at: tempRootURL)
        }
        super.tearDown()
    }

    func testOfflineSearchInstallDependenciesDisableCheckUpdatesUpdatePreservingStateAndRemove() async throws {
        let depBytes = Data("fabric-api-jar-bytes-v1".utf8)
        let depSHA1 = SHA1Digest.hex(of: depBytes)
        let depSHA512 = SHA512Digest.hex(of: depBytes)

        let rootBytesV1 = Data("sodium-jar-bytes-v1".utf8)
        let rootSHA1V1 = SHA1Digest.hex(of: rootBytesV1)
        let rootSHA512V1 = SHA512Digest.hex(of: rootBytesV1)

        let rootBytesV2 = Data("sodium-jar-bytes-v2".utf8)
        let rootSHA1V2 = SHA1Digest.hex(of: rootBytesV2)
        let rootSHA512V2 = SHA512Digest.hex(of: rootBytesV2)

        let store = IntegrationCatalogState(
            depBytes: depBytes,
            depSHA1: depSHA1,
            depSHA512: depSHA512,
            rootBytesV1: rootBytesV1,
            rootSHA1V1: rootSHA1V1,
            rootSHA512V1: rootSHA512V1,
            rootBytesV2: rootBytesV2,
            rootSHA1V2: rootSHA1V2,
            rootSHA512V2: rootSHA512V2
        )

        let httpClient = IntegrationModHTTPClient(store: store)
        let modrinth = ModrinthAPIClient(httpClient: httpClient, logger: IntegrationSilentLogger())
        let curseforge = CurseForgeAPIClient(
            httpClient: httpClient,
            configuration: CurseForgeConfiguration(apiKey: "test-cf-key"),
            logger: IntegrationSilentLogger()
        )
        let registry = ModProviderRegistry(providers: [modrinth, curseforge])
        let contentRepo = FileInstanceContentRepository(paths: paths)
        let downloader = DownloadEngine(
            httpClient: httpClient,
            paths: paths,
            logger: IntegrationSilentLogger(),
            maxTransientRetries: 1,
            maxChecksumRetries: 0,
            baseRetryDelayNanoseconds: 1_000_000
        )
        let coordinator = ModCoordinator(
            providerRegistry: registry,
            contentRepository: contentRepo,
            downloader: downloader,
            logger: IntegrationSilentLogger()
        )

        let instance = MinecraftInstance(
            name: "Fabric 1.21.4",
            gameVersion: "1.21.4",
            loader: LoaderConfiguration(type: .fabric, version: "0.16.9")
        )

        // 1. Search
        let searchResults = try await coordinator.search(
            ModSearchQuery(query: "sodium", kind: .mod, provider: .modrinth, gameVersion: "1.21.4", loader: .fabric)
        )
        XCTAssertEqual(searchResults.count, 1)
        let sodium = searchResults[0]

        // 2. Install root + transitive dependency
        let installedAfterInstall = try await coordinator.install(project: sodium, version: nil, into: instance)
        XCTAssertEqual(Set(installedAfterInstall.map(\.filename)), Set(["fabric-api-0.100.0.jar", "sodium-0.6.0.jar"]))
        let modsDir = contentRepo.contentDirectoryURL(for: instance, kind: .mod)
        XCTAssertEqual(try Data(contentsOf: modsDir.appendingPathComponent("fabric-api-0.100.0.jar")), depBytes)
        XCTAssertEqual(try Data(contentsOf: modsDir.appendingPathComponent("sodium-0.6.0.jar")), rootBytesV1)

        // 3. Disable Sodium on disk
        let sodiumItem = try XCTUnwrap(installedAfterInstall.first(where: { $0.baseFilename == "sodium-0.6.0.jar" }))
        let disabledSodium = try await coordinator.toggleEnabled(sodiumItem, enabled: false, in: instance)
        XCTAssertEqual(disabledSodium.filename, "sodium-0.6.0.jar.disabled")
        XCTAssertFalse(disabledSodium.isEnabled)

        // 4. Publish newer version upstream and check updates
        await store.publishSodiumV2()
        let checked = try await coordinator.checkForUpdates(for: instance, kind: .mod)
        let sodiumWithUpdate = try XCTUnwrap(checked.first(where: { $0.baseFilename == "sodium-0.6.0.jar" }))
        XCTAssertEqual(sodiumWithUpdate.availableUpdate?.id, "ver-sodium-2")

        // 5. Apply update while disabled -> preserves disabled state and replaces old jar
        let updatedItem = try await coordinator.update(
            sodiumWithUpdate,
            to: try XCTUnwrap(sodiumWithUpdate.availableUpdate),
            in: instance
        )
        XCTAssertEqual(updatedItem.filename, "sodium-0.6.1.jar.disabled")
        XCTAssertFalse(updatedItem.isEnabled)
        XCTAssertFalse(FileManager.default.fileExists(atPath: modsDir.appendingPathComponent("sodium-0.6.0.jar.disabled").path))
        XCTAssertEqual(try Data(contentsOf: modsDir.appendingPathComponent("sodium-0.6.1.jar.disabled")), rootBytesV2)

        // 6. Remove updated mod
        try await coordinator.remove(updatedItem, from: instance)
        let remaining = try await coordinator.listInstalledContent(for: instance, kind: .mod)
        XCTAssertEqual(remaining.map(\.filename), ["fabric-api-0.100.0.jar"])
    }

    func testCurseForgeExternalDownloadModThrowsClearDomainError() async throws {
        let httpClient = ExternalOnlyCurseForgeHTTPClient()
        let registry = ModProviderRegistry(providers: [
            CurseForgeAPIClient(
                httpClient: httpClient,
                configuration: CurseForgeConfiguration(apiKey: "cf-key"),
                logger: IntegrationSilentLogger()
            ),
        ])
        let coordinator = ModCoordinator(
            providerRegistry: registry,
            contentRepository: FileInstanceContentRepository(paths: paths),
            downloader: DownloadEngine(httpClient: httpClient, paths: paths, logger: IntegrationSilentLogger()),
            logger: IntegrationSilentLogger()
        )
        let instance = MinecraftInstance(
            name: "NeoForge Test",
            gameVersion: "1.21.4",
            loader: LoaderConfiguration(type: .neoforge, version: "21.4.0")
        )
        let project = ModSearchResult(
            provider: .curseforge,
            projectID: "999",
            slug: "restricted-mod",
            title: "Restricted Mod",
            summary: "Author opted out",
            author: "author",
            kind: .mod,
            webURL: URL(string: "https://www.curseforge.com/minecraft/mc-mods/restricted-mod")
        )

        do {
            _ = try await coordinator.install(project: project, version: nil, into: instance)
            XCTFail("Expected externalDownloadRequired error")
        } catch let error as ModError {
            guard case let .externalDownloadRequired(name, url) = error else {
                XCTFail("Unexpected ModError: \(error)")
                return
            }
            XCTAssertEqual(name, "Restricted Mod")
            XCTAssertEqual(url?.absoluteString, "https://www.curseforge.com/minecraft/mc-mods/restricted-mod")
        }
    }
}

private actor IntegrationCatalogState {
    let depBytes: Data
    let depSHA1: String
    let depSHA512: String
    let rootBytesV1: Data
    let rootSHA1V1: String
    let rootSHA512V1: String
    let rootBytesV2: Data
    let rootSHA1V2: String
    let rootSHA512V2: String
    private(set) var hasV2 = false

    init(
        depBytes: Data,
        depSHA1: String,
        depSHA512: String,
        rootBytesV1: Data,
        rootSHA1V1: String,
        rootSHA512V1: String,
        rootBytesV2: Data,
        rootSHA1V2: String,
        rootSHA512V2: String
    ) {
        self.depBytes = depBytes
        self.depSHA1 = depSHA1
        self.depSHA512 = depSHA512
        self.rootBytesV1 = rootBytesV1
        self.rootSHA1V1 = rootSHA1V1
        self.rootSHA512V1 = rootSHA512V1
        self.rootBytesV2 = rootBytesV2
        self.rootSHA1V2 = rootSHA1V2
        self.rootSHA512V2 = rootSHA512V2
    }

    func publishSodiumV2() {
        hasV2 = true
    }
}

private actor IntegrationModHTTPClient: HTTPClient {
    let store: IntegrationCatalogState

    init(store: IntegrationCatalogState) {
        self.store = store
    }

    func data(for request: HTTPRequest) async throws -> HTTPResponse {
        let path = request.url.path
        if path.hasSuffix("/v2/search") {
            let body = """
            {
              "hits": [
                {
                  "project_id": "proj-sodium",
                  "slug": "sodium",
                  "title": "Sodium",
                  "description": "Fast renderer",
                  "author": "jellysquid3",
                  "downloads": 999999
                }
              ]
            }
            """.data(using: .utf8)!
            return HTTPResponse(statusCode: 200, data: body)
        }

        if path == "/v2/project/proj-sodium/version" {
            let hasV2 = await store.hasV2
            var versions: [String] = []
            if hasV2 {
                versions.append("""
                {
                  "id": "ver-sodium-2",
                  "project_id": "proj-sodium",
                  "name": "Sodium 0.6.1",
                  "version_number": "0.6.1",
                  "game_versions": ["1.21.4"],
                  "loaders": ["fabric"],
                  "date_published": "2025-02-01T12:00:00Z",
                  "files": [
                    {
                      "url": "https://cdn.modrinth.test/sodium-0.6.1.jar",
                      "filename": "sodium-0.6.1.jar",
                      "primary": true,
                      "size": \(store.rootBytesV2.count),
                      "hashes": { "sha1": "\(store.rootSHA1V2)", "sha512": "\(store.rootSHA512V2)" }
                    }
                  ],
                  "dependencies": [
                    { "project_id": "proj-fapi", "version_id": "ver-fapi-1", "dependency_type": "required" }
                  ]
                }
                """)
            }
            versions.append("""
            {
              "id": "ver-sodium-1",
              "project_id": "proj-sodium",
              "name": "Sodium 0.6.0",
              "version_number": "0.6.0",
              "game_versions": ["1.21.4"],
              "loaders": ["fabric"],
              "date_published": "2025-01-01T12:00:00Z",
              "files": [
                {
                  "url": "https://cdn.modrinth.test/sodium-0.6.0.jar",
                  "filename": "sodium-0.6.0.jar",
                  "primary": true,
                  "size": \(store.rootBytesV1.count),
                  "hashes": { "sha1": "\(store.rootSHA1V1)", "sha512": "\(store.rootSHA512V1)" }
                }
              ],
              "dependencies": [
                { "project_id": "proj-fapi", "version_id": "ver-fapi-1", "dependency_type": "required" }
              ]
            }
            """)
            return HTTPResponse(statusCode: 200, data: Data("[\(versions.joined(separator: ","))]".utf8))
        }

        if path == "/v2/version/ver-fapi-1" {
            let body = """
            {
              "id": "ver-fapi-1",
              "project_id": "proj-fapi",
              "name": "Fabric API 0.100.0",
              "version_number": "0.100.0",
              "game_versions": ["1.21.4"],
              "loaders": ["fabric"],
              "date_published": "2025-01-01T10:00:00Z",
              "files": [
                {
                  "url": "https://cdn.modrinth.test/fabric-api-0.100.0.jar",
                  "filename": "fabric-api-0.100.0.jar",
                  "primary": true,
                  "size": \(store.depBytes.count),
                  "hashes": { "sha1": "\(store.depSHA1)", "sha512": "\(store.depSHA512)" }
                }
              ],
              "dependencies": []
            }
            """.data(using: .utf8)!
            return HTTPResponse(statusCode: 200, data: body)
        }

        if path == "/v2/project/proj-fapi/version" {
            let body = """
            [
              {
                "id": "ver-fapi-1",
                "project_id": "proj-fapi",
                "name": "Fabric API 0.100.0",
                "version_number": "0.100.0",
                "game_versions": ["1.21.4"],
                "loaders": ["fabric"],
                "date_published": "2025-01-01T10:00:00Z",
                "files": [
                  {
                    "url": "https://cdn.modrinth.test/fabric-api-0.100.0.jar",
                    "filename": "fabric-api-0.100.0.jar",
                    "primary": true,
                    "size": \(store.depBytes.count),
                    "hashes": { "sha1": "\(store.depSHA1)", "sha512": "\(store.depSHA512)" }
                  }
                ],
                "dependencies": []
              }
            ]
            """.data(using: .utf8)!
            return HTTPResponse(statusCode: 200, data: body)
        }

        if path == "/fabric-api-0.100.0.jar" {
            return HTTPResponse(statusCode: 200, data: store.depBytes)
        }
        if path == "/sodium-0.6.0.jar" {
            return HTTPResponse(statusCode: 200, data: store.rootBytesV1)
        }
        if path == "/sodium-0.6.1.jar" {
            return HTTPResponse(statusCode: 200, data: store.rootBytesV2)
        }

        return HTTPResponse(statusCode: 404, data: Data())
    }
}

private actor ExternalOnlyCurseForgeHTTPClient: HTTPClient {
    func data(for request: HTTPRequest) async throws -> HTTPResponse {
        let body = """
        {
          "data": [
            {
              "id": 777,
              "modId": 999,
              "displayName": "restricted-1.0.jar",
              "fileName": "restricted-1.0.jar",
              "downloadUrl": null,
              "fileLength": 512,
              "gameVersions": ["1.21.4", "NeoForge"]
            }
          ]
        }
        """.data(using: .utf8)!
        return HTTPResponse(statusCode: 200, data: body)
    }
}

private struct IntegrationSilentLogger: AppLogging {
    func debug(_ message: String, category: LogCategory) {}
    func info(_ message: String, category: LogCategory) {}
    func warning(_ message: String, category: LogCategory) {}
    func error(_ message: String, category: LogCategory) {}
}
