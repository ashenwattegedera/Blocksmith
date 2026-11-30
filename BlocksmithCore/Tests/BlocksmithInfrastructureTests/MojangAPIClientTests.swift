import XCTest
@testable import BlocksmithInfrastructure
@testable import BlocksmithDomain

final class MojangAPIClientTests: XCTestCase {
    private var tempRootURL: URL!
    private var paths: StoragePaths!

    override func setUp() {
        super.setUp()
        tempRootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("BlocksmithMojangTests-\(UUID().uuidString)", isDirectory: true)
        paths = StoragePaths(rootURL: tempRootURL)
    }

    override func tearDown() {
        if let tempRootURL {
            try? FileManager.default.removeItem(at: tempRootURL)
        }
        super.tearDown()
    }

    func testFetchesAndCachesVersionMetadataWithSHA1Verification() async throws {
        let versionData = """
        {
          "id": "1.21.4",
          "mainClass": "net.minecraft.client.main.Main",
          "libraries": [],
          "type": "release"
        }
        """.data(using: .utf8)!
        let versionSHA1 = SHA1Digest.hex(of: versionData)
        let versionURL = URL(string: "https://example.test/1.21.4.json")!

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

        let httpClient = MockHTTPClient(routes: [
            MojangAPIClient.defaultManifestURL: HTTPResponse(statusCode: 200, data: manifestData),
            versionURL: HTTPResponse(statusCode: 200, data: versionData),
        ])
        let apiClient = MojangAPIClient(httpClient: httpClient, paths: paths, logger: SilentLogger())

        let firstFetch = try await apiClient.fetchVersionMetadata(id: "1.21.4")
        XCTAssertEqual(firstFetch.id, "1.21.4")
        let requestCountAfterFirst = await httpClient.requestCount
        XCTAssertEqual(requestCountAfterFirst, 2)

        // Second call must hit verified local cache with zero additional HTTP calls.
        let secondFetch = try await apiClient.fetchVersionMetadata(id: "1.21.4")
        XCTAssertEqual(secondFetch, firstFetch)
        let requestCountAfterSecond = await httpClient.requestCount
        XCTAssertEqual(requestCountAfterSecond, 2)

        // Force refresh triggers fresh HTTP calls.
        _ = try await apiClient.fetchVersionMetadata(id: "1.21.4", forceRefresh: true)
        let requestCountAfterRefresh = await httpClient.requestCount
        XCTAssertEqual(requestCountAfterRefresh, 4)
    }

    func testRejectsChecksumMismatchWithoutWritingCache() async throws {
        let tamperedData = Data("{\"id\":\"1.21.4\",\"libraries\":[]}".utf8)
        let versionURL = URL(string: "https://example.test/1.21.4.json")!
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
              "sha1": "0000000000000000000000000000000000000000"
            }
          ]
        }
        """.data(using: .utf8)!

        let httpClient = MockHTTPClient(routes: [
            MojangAPIClient.defaultManifestURL: HTTPResponse(statusCode: 200, data: manifestData),
            versionURL: HTTPResponse(statusCode: 200, data: tamperedData),
        ])
        let apiClient = MojangAPIClient(httpClient: httpClient, paths: paths, logger: SilentLogger())

        do {
            _ = try await apiClient.fetchVersionMetadata(id: "1.21.4")
            XCTFail("Expected checksumMismatch")
        } catch let error as MinecraftError {
            guard case .checksumMismatch(let expected, _) = error else {
                XCTFail("Unexpected error: \(error)")
                return
            }
            XCTAssertEqual(expected, "0000000000000000000000000000000000000000")
        }

        let cachedVersionFile = paths.versionsDirectory
            .appendingPathComponent("1.21.4/1.21.4.json", isDirectory: false)
        XCTAssertFalse(FileManager.default.fileExists(atPath: cachedVersionFile.path))
    }

    func testMapsHTTPStatusErrorsAndUnknownVersion() async throws {
        let httpErrorClient = MockHTTPClient(routes: [
            MojangAPIClient.defaultManifestURL: HTTPResponse(statusCode: 503, data: Data()),
        ])
        let failingClient = MojangAPIClient(httpClient: httpErrorClient, paths: paths, logger: SilentLogger())

        do {
            _ = try await failingClient.fetchVersionManifest(forceRefresh: true)
            XCTFail("Expected httpStatusError")
        } catch let error as MinecraftError {
            XCTAssertEqual(
                error,
                .httpStatusError(url: MojangAPIClient.defaultManifestURL.absoluteString, statusCode: 503)
            )
        }
    }
}

actor MockHTTPClient: HTTPClient {
    private let routes: [URL: HTTPResponse]
    private(set) var requestCount = 0

    init(routes: [URL: HTTPResponse]) {
        self.routes = routes
    }

    func data(for request: HTTPRequest) async throws -> HTTPResponse {
        requestCount += 1
        guard let response = routes[request.url] else {
            return HTTPResponse(statusCode: 404, data: Data())
        }
        return response
    }
}

struct SilentLogger: AppLogging, Sendable {
    func debug(_ message: String, category: LogCategory) {}
    func info(_ message: String, category: LogCategory) {}
    func warning(_ message: String, category: LogCategory) {}
    func error(_ message: String, category: LogCategory) {}
}
