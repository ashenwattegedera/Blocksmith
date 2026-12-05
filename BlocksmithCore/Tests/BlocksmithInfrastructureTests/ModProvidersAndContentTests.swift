import XCTest
@testable import BlocksmithInfrastructure
@testable import BlocksmithDomain

final class ModProvidersAndContentTests: XCTestCase {
    private var tempRootURL: URL!
    private var paths: StoragePaths!

    override func setUp() {
        super.setUp()
        tempRootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("BlocksmithModInfraTests-\(UUID().uuidString)", isDirectory: true)
        paths = StoragePaths(rootURL: tempRootURL)
    }

    override func tearDown() {
        if let tempRootURL {
            try? FileManager.default.removeItem(at: tempRootURL)
        }
        super.tearDown()
    }

    // MARK: - DownloadEngine SHA-512

    func testDownloadEngineVerifiesExpectedSHA512AndRejectsMismatch() async throws {
        let payload = Data("verified-mod-jar-bytes".utf8)
        let sha512 = SHA512Digest.hex(of: payload)
        let goodURL = URL(string: "https://cdn.modrinth.test/sodium.jar")!
        let destination = paths.stagingDirectory.appendingPathComponent("out/sodium.jar")

        let httpClient = ModMockHTTPClient { _ in
            HTTPResponse(statusCode: 200, data: payload)
        }
        let engine = DownloadEngine(
            httpClient: httpClient,
            paths: paths,
            logger: ModSilentLogger(),
            maxTransientRetries: 1,
            maxChecksumRetries: 0,
            baseRetryDelayNanoseconds: 1_000_000
        )

        let goodResult = try await engine.download(
            DownloadRequest(
                title: "sodium.jar",
                subtitle: "Mod",
                category: .mod,
                url: goodURL,
                destinationURL: destination,
                expectedSHA1: nil,
                expectedSHA512: sha512,
                expectedSize: payload.count
            )
        )
        XCTAssertFalse(goodResult.wasCacheHit)
        XCTAssertEqual(try Data(contentsOf: destination), payload)

        // Second call hits verified SHA-512 cache without network request.
        let cachedResult = try await engine.download(
            DownloadRequest(
                title: "sodium.jar",
                subtitle: "Mod",
                category: .mod,
                url: goodURL,
                destinationURL: destination,
                expectedSHA1: nil,
                expectedSHA512: sha512,
                expectedSize: payload.count
            )
        )
        XCTAssertTrue(cachedResult.wasCacheHit)
        let callsAfterGood = await httpClient.capturedRequests.count
        XCTAssertEqual(callsAfterGood, 1)

        // Mismatched SHA-512 must fail without committing output.
        let badDestination = paths.stagingDirectory.appendingPathComponent("out/bad.jar")
        do {
            _ = try await engine.download(
                DownloadRequest(
                    title: "bad.jar",
                    subtitle: "Mod",
                    category: .mod,
                    url: URL(string: "https://cdn.modrinth.test/bad.jar")!,
                    destinationURL: badDestination,
                    expectedSHA1: nil,
                    expectedSHA512: String(repeating: "0", count: 128),
                    expectedSize: payload.count
                )
            )
            XCTFail("Expected checksum mismatch failure")
        } catch let error as DownloadError {
            guard case .checksumMismatch = error else {
                XCTFail("Expected checksumMismatch, got \(error)")
                return
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: badDestination.path))
        }
    }

    // MARK: - ModrinthAPIClient

    func testModrinthSearchAndVersionParsingAcrossKinds() async throws {
        let searchJSON = """
        {
          "hits": [
            {
              "project_id": "AANobbMI",
              "slug": "sodium",
              "title": "Sodium",
              "description": "Modern rendering engine",
              "author": "jellysquid3",
              "downloads": 5000000,
              "icon_url": "https://cdn.modrinth.com/icon.png"
            }
          ]
        }
        """.data(using: .utf8)!

        let versionJSON = """
        [
          {
            "id": "ver-123",
            "project_id": "AANobbMI",
            "name": "Sodium 0.6.5",
            "version_number": "mc1.21.4-0.6.5",
            "game_versions": ["1.21.4"],
            "loaders": ["fabric"],
            "date_published": "2025-01-10T12:00:00Z",
            "files": [
              {
                "url": "https://cdn.modrinth.com/data/AANobbMI/versions/ver-123/sodium-fabric-0.6.5.jar",
                "filename": "sodium-fabric-0.6.5.jar",
                "primary": true,
                "size": 1024,
                "hashes": {
                  "sha1": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
                  "sha512": "\(String(repeating: "b", count: 128))"
                }
              }
            ],
            "dependencies": [
              {
                "project_id": "P7dR8mSH",
                "version_id": "ver-fapi",
                "dependency_type": "required"
              }
            ]
          }
        ]
        """.data(using: .utf8)!

        let httpClient = ModMockHTTPClient { request in
            if request.url.path.hasSuffix("/search") {
                return HTTPResponse(statusCode: 200, data: searchJSON)
            }
            return HTTPResponse(statusCode: 200, data: versionJSON)
        }
        let client = ModrinthAPIClient(httpClient: httpClient, logger: ModSilentLogger())

        let modResults = try await client.search(
            ModSearchQuery(query: "sodium", kind: .mod, provider: .modrinth, gameVersion: "1.21.4", loader: .fabric)
        )
        XCTAssertEqual(modResults.count, 1)
        XCTAssertEqual(modResults[0].projectID, "AANobbMI")
        XCTAssertEqual(modResults[0].title, "Sodium")
        XCTAssertEqual(modResults[0].webURL?.absoluteString, "https://modrinth.com/mod/sodium")

        // Verify shader facet omits loader filter and maps kind to "shader".
        _ = try await client.search(
            ModSearchQuery(query: "bsl", kind: .shaderPack, provider: .modrinth, gameVersion: "1.21.4", loader: .fabric)
        )
        let captured = await httpClient.capturedRequests
        let shaderFacets = URLComponents(url: captured[1].url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "facets" })?.value ?? ""
        XCTAssertTrue(shaderFacets.contains("project_type:shader"))
        XCTAssertFalse(shaderFacets.contains("categories:fabric"))

        let versions = try await client.compatibleVersions(
            projectID: "AANobbMI",
            kind: .mod,
            gameVersion: "1.21.4",
            loader: .fabric
        )
        XCTAssertEqual(versions.count, 1)
        XCTAssertEqual(versions[0].primaryFile?.sha1, "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa")
        XCTAssertEqual(versions[0].primaryFile?.sha512, String(repeating: "b", count: 128))
        XCTAssertEqual(versions[0].dependencies, [
            ModDependency(projectID: "P7dR8mSH", versionID: "ver-fapi", dependencyType: .required),
        ])
    }

    // MARK: - CurseForgeAPIClient

    func testCurseForgeRequiresAPIKeyAndSendsHeadersAndHandlesExternalDistribution() async throws {
        let unconfigured = CurseForgeAPIClient(
            httpClient: ModMockHTTPClient { _ in HTTPResponse(statusCode: 200, data: Data()) },
            configuration: CurseForgeConfiguration(apiKey: "   "),
            logger: ModSilentLogger()
        )
        XCTAssertFalse(unconfigured.isConfigured)
        do {
            _ = try await unconfigured.search(ModSearchQuery(query: "jei", provider: .curseforge, gameVersion: "1.21.4"))
            XCTFail("Expected curseForgeAPIKeyMissing")
        } catch let error as ModError {
            XCTAssertEqual(error, .curseForgeAPIKeyMissing)
        }

        let searchData = """
        {
          "data": [
            {
              "id": 238222,
              "name": "Just Enough Items",
              "slug": "jei",
              "summary": "Item & Recipe Viewer",
              "downloadCount": 123456,
              "authors": [{ "name": "mezz" }],
              "links": { "websiteUrl": "https://www.curseforge.com/minecraft/mc-mods/jei" }
            }
          ]
        }
        """.data(using: .utf8)!

        let filesData = """
        {
          "data": [
            {
              "id": 9001,
              "modId": 238222,
              "displayName": "jei-1.21.4.jar",
              "fileName": "jei-1.21.4.jar",
              "downloadUrl": null,
              "fileLength": 4096,
              "hashes": [{ "value": "cccccccccccccccccccccccccccccccccccccccc", "algo": 1 }],
              "gameVersions": ["1.21.4", "NeoForge"],
              "dependencies": [{ "modId": 100, "relationType": 3 }]
            }
          ]
        }
        """.data(using: .utf8)!

        let httpClient = ModMockHTTPClient { request in
            if request.url.path.hasSuffix("/mods/search") {
                return HTTPResponse(statusCode: 200, data: searchData)
            }
            return HTTPResponse(statusCode: 200, data: filesData)
        }
        let client = CurseForgeAPIClient(
            httpClient: httpClient,
            configuration: CurseForgeConfiguration(apiKey: "cf-secret-key"),
            logger: ModSilentLogger()
        )
        XCTAssertTrue(client.isConfigured)

        let hits = try await client.search(
            ModSearchQuery(query: "jei", kind: .mod, provider: .curseforge, gameVersion: "1.21.4", loader: .neoforge)
        )
        XCTAssertEqual(hits.count, 1)
        XCTAssertEqual(hits[0].projectID, "238222")
        XCTAssertEqual(hits[0].author, "mezz")

        let versions = try await client.compatibleVersions(
            projectID: "238222",
            kind: .mod,
            gameVersion: "1.21.4",
            loader: .neoforge
        )
        XCTAssertEqual(versions.count, 1)
        XCTAssertNil(versions[0].primaryFile?.url)
        XCTAssertEqual(versions[0].dependencies, [
            ModDependency(projectID: "100", versionID: nil, dependencyType: .required),
        ])

        let captured = await httpClient.capturedRequests
        XCTAssertEqual(captured[0].headers["x-api-key"], "cf-secret-key")
        let queryItems = URLComponents(url: captured[0].url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(queryItems.first(where: { $0.name == "classId" })?.value, "6")
        XCTAssertEqual(queryItems.first(where: { $0.name == "modLoaderType" })?.value, "6")
    }

    // MARK: - FileInstanceContentRepository

    func testFileInstanceContentRepositoryListsTogglesRemovesAndGuardsTraversal() async throws {
        let repository = FileInstanceContentRepository(paths: paths)
        let instance = MinecraftInstance(name: "Modded", gameVersion: "1.21.4")
        let modsDir = repository.contentDirectoryURL(for: instance, kind: .mod)
        let shadersDir = repository.contentDirectoryURL(for: instance, kind: .shaderPack)
        try FileManager.default.createDirectory(at: modsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: shadersDir, withIntermediateDirectories: true)

        try Data("jar1".utf8).write(to: modsDir.appendingPathComponent("alpha.jar"))
        try Data("jar2".utf8).write(to: modsDir.appendingPathComponent("beta.jar.disabled"))
        try Data("note".utf8).write(to: modsDir.appendingPathComponent("README.txt"))
        try Data("shader".utf8).write(to: shadersDir.appendingPathComponent("complementary.zip"))

        try await repository.saveManifest(
            InstalledContentManifest(items: [
                InstalledContentRecord(
                    kind: .mod,
                    baseFilename: "alpha.jar",
                    provider: .modrinth,
                    projectID: "proj-alpha",
                    projectName: "Alpha Mod",
                    versionID: "v1",
                    versionNumber: "1.0.0"
                ),
            ]),
            for: instance.id
        )

        let listedMods = try await repository.listInstalledContent(for: instance, kind: .mod)
        XCTAssertEqual(listedMods.map(\.filename), ["alpha.jar", "beta.jar.disabled"])
        XCTAssertEqual(listedMods[0].isEnabled, true)
        XCTAssertEqual(listedMods[0].record?.projectName, "Alpha Mod")
        XCTAssertEqual(listedMods[1].isEnabled, false)

        let listedShaders = try await repository.listInstalledContent(for: instance, kind: .shaderPack)
        XCTAssertEqual(listedShaders.map(\.filename), ["complementary.zip"])

        let disabledAlpha = try await repository.setEnabled(false, filename: "alpha.jar", kind: .mod, for: instance)
        XCTAssertEqual(disabledAlpha.filename, "alpha.jar.disabled")
        XCTAssertFalse(disabledAlpha.isEnabled)
        XCTAssertTrue(FileManager.default.fileExists(atPath: modsDir.appendingPathComponent("alpha.jar.disabled").path))

        try await repository.removeContent(filename: "alpha.jar.disabled", kind: .mod, for: instance)
        XCTAssertFalse(FileManager.default.fileExists(atPath: modsDir.appendingPathComponent("alpha.jar.disabled").path))
        let updatedManifest = try await repository.loadManifest(for: instance.id)
        XCTAssertTrue(updatedManifest.items.isEmpty)

        do {
            _ = try await repository.setEnabled(false, filename: "../escape.jar", kind: .mod, for: instance)
            XCTFail("Expected invalidFilename error")
        } catch let error as ModError {
            guard case .invalidFilename = error else {
                XCTFail("Unexpected error: \(error)")
                return
            }
        }
    }
}

private actor ModMockHTTPClient: HTTPClient {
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

private struct ModSilentLogger: AppLogging {
    func debug(_ message: String, category: LogCategory) {}
    func info(_ message: String, category: LogCategory) {}
    func warning(_ message: String, category: LogCategory) {}
    func error(_ message: String, category: LogCategory) {}
}
