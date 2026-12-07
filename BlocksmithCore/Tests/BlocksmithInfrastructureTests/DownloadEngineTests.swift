import XCTest
@testable import BlocksmithInfrastructure
@testable import BlocksmithDomain

final class DownloadEngineTests: XCTestCase {
    private var tempRootURL: URL!
    private var paths: StoragePaths!

    override func setUp() {
        super.setUp()
        tempRootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("BlocksmithDownloadTests-\(UUID().uuidString)", isDirectory: true)
        paths = StoragePaths(rootURL: tempRootURL)
    }

    override func tearDown() {
        if let tempRootURL {
            try? FileManager.default.removeItem(at: tempRootURL)
        }
        super.tearDown()
    }

    func testVerifiedDownloadWritesDestinationAndLeavesStagingClean() async throws {
        let payload = Data("blocksmith-verified-client".utf8)
        let sha1 = SHA1Digest.hex(of: payload)
        let url = URL(string: "https://example.test/client.jar")!
        let destination = paths.versionsDirectory.appendingPathComponent("1.21.4/1.21.4.jar")

        let httpClient = DownloadMockHTTPClient { _ in
            HTTPResponse(statusCode: 200, data: payload)
        }
        let engine = makeEngine(httpClient: httpClient)

        let request = DownloadRequest(
            title: "1.21.4.jar",
            subtitle: "Minecraft Client",
            category: .client,
            url: url,
            destinationURL: destination,
            expectedSHA1: sha1,
            expectedSize: payload.count
        )

        let result = try await engine.download(request)

        XCTAssertFalse(result.wasCacheHit)
        XCTAssertEqual(result.sha1, sha1)
        XCTAssertEqual(result.bytesWritten, Int64(payload.count))
        XCTAssertEqual(try Data(contentsOf: destination), payload)
        XCTAssertTrue(stagingPartFiles().isEmpty)
        let requestCount = await httpClient.requestCount(for: url)
        XCTAssertEqual(requestCount, 1)
    }

    func testCacheShortCircuitSkipsNetworkWhenHashAndSizeMatch() async throws {
        let payload = Data("cached-library-bytes".utf8)
        let sha1 = SHA1Digest.hex(of: payload)
        let url = URL(string: "https://example.test/lib.jar")!
        let destination = paths.librariesDirectory.appendingPathComponent("com/example/lib/1.0/lib-1.0.jar")

        let httpClient = DownloadMockHTTPClient { _ in
            HTTPResponse(statusCode: 200, data: payload)
        }
        let engine = makeEngine(httpClient: httpClient)
        let request = DownloadRequest(
            title: "lib-1.0.jar",
            subtitle: "com.example",
            category: .library,
            url: url,
            destinationURL: destination,
            expectedSHA1: sha1,
            expectedSize: payload.count
        )

        let first = try await engine.download(request)
        XCTAssertFalse(first.wasCacheHit)

        let second = try await engine.download(request)
        XCTAssertTrue(second.wasCacheHit)
        XCTAssertEqual(second.sha1, sha1)
        let totalRequests = await httpClient.totalRequestCount()
        XCTAssertEqual(totalRequests, 1)
    }

    func testTransientHTTP503RetriesAndSucceedsOnThirdAttempt() async throws {
        let payload = Data("recovered-after-503".utf8)
        let sha1 = SHA1Digest.hex(of: payload)
        let url = URL(string: "https://example.test/flaky.jar")!
        let destination = paths.librariesDirectory.appendingPathComponent("flaky.jar")

        let httpClient = DownloadMockHTTPClient { attempt in
            if attempt <= 2 {
                return HTTPResponse(statusCode: 503, data: Data())
            }
            return HTTPResponse(statusCode: 200, data: payload)
        }
        let engine = makeEngine(httpClient: httpClient, maxTransientRetries: 3)

        let result = try await engine.download(
            DownloadRequest(
                title: "flaky.jar",
                subtitle: "Retry Test",
                category: .library,
                url: url,
                destinationURL: destination,
                expectedSHA1: sha1,
                expectedSize: payload.count
            )
        )

        XCTAssertEqual(result.sha1, sha1)
        let requests = await httpClient.totalRequestCount()
        XCTAssertEqual(requests, 3)
    }

    func testNonRetryableHTTP404FailsImmediatelyWithoutRetry() async throws {
        let url = URL(string: "https://example.test/missing.jar")!
        let destination = paths.librariesDirectory.appendingPathComponent("missing.jar")

        let httpClient = DownloadMockHTTPClient { _ in
            HTTPResponse(statusCode: 404, data: Data())
        }
        let engine = makeEngine(httpClient: httpClient, maxTransientRetries: 3)

        do {
            _ = try await engine.download(
                DownloadRequest(
                    title: "missing.jar",
                    subtitle: "404 Test",
                    category: .library,
                    url: url,
                    destinationURL: destination
                )
            )
            XCTFail("Expected HTTP 404 DownloadError")
        } catch let error as DownloadError {
            XCTAssertEqual(error, .httpStatus(url: url.absoluteString, statusCode: 404))
        }

        let requests = await httpClient.totalRequestCount()
        XCTAssertEqual(requests, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
    }

    func testChecksumMismatchRetriesOnceRejectsAndLeavesDestinationAbsent() async throws {
        let payload = Data("corrupted-bytes".utf8)
        let wrongSHA1 = String(repeating: "0", count: 40)
        let url = URL(string: "https://example.test/bad.jar")!
        let destination = paths.librariesDirectory.appendingPathComponent("bad.jar")

        let httpClient = DownloadMockHTTPClient { _ in
            HTTPResponse(statusCode: 200, data: payload)
        }
        let engine = makeEngine(httpClient: httpClient, maxChecksumRetries: 1)

        do {
            _ = try await engine.download(
                DownloadRequest(
                    title: "bad.jar",
                    subtitle: "Checksum Test",
                    category: .library,
                    url: url,
                    destinationURL: destination,
                    expectedSHA1: wrongSHA1,
                    expectedSize: payload.count
                )
            )
            XCTFail("Expected checksumMismatch error")
        } catch let error as DownloadError {
            if case .checksumMismatch(_, let expected, let actual) = error {
                XCTAssertEqual(expected, wrongSHA1)
                XCTAssertEqual(actual, SHA1Digest.hex(of: payload))
            } else {
                XCTFail("Unexpected DownloadError: \(error)")
            }
        }

        let requests = await httpClient.totalRequestCount()
        XCTAssertEqual(requests, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
        XCTAssertTrue(stagingPartFiles().isEmpty)
    }

    func testSizeMismatchRejectsAndLeavesDestinationAbsent() async throws {
        let payload = Data("short-payload".utf8)
        let url = URL(string: "https://example.test/size.jar")!
        let destination = paths.librariesDirectory.appendingPathComponent("size.jar")

        let httpClient = DownloadMockHTTPClient { _ in
            HTTPResponse(statusCode: 200, data: payload)
        }
        let engine = makeEngine(httpClient: httpClient)

        do {
            _ = try await engine.download(
                DownloadRequest(
                    title: "size.jar",
                    subtitle: "Size Test",
                    category: .library,
                    url: url,
                    destinationURL: destination,
                    expectedSHA1: SHA1Digest.hex(of: payload),
                    expectedSize: payload.count + 100
                )
            )
            XCTFail("Expected sizeMismatch error")
        } catch let error as DownloadError {
            XCTAssertEqual(
                error,
                .sizeMismatch(url: url.absoluteString, expected: payload.count + 100, actual: payload.count)
            )
        }

        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
    }

    func testBoundedConcurrencyCapsSimultaneousHTTPRequests() async throws {
        let httpClient = DownloadMockHTTPClient(delayNanoseconds: 30_000_000) { _ in
            HTTPResponse(statusCode: 200, data: Data("ok".utf8))
        }
        let engine = makeEngine(httpClient: httpClient)

        let requests: [DownloadRequest] = (0..<10).map { index in
            DownloadRequest(
                title: "asset-\(index)",
                subtitle: "Batch",
                category: .asset,
                url: URL(string: "https://example.test/assets/\(index)")!,
                destinationURL: paths.assetObjectsDirectory.appendingPathComponent("item-\(index)"),
                expectedSHA1: SHA1Digest.hex(of: Data("ok".utf8)),
                expectedSize: 2
            )
        }

        var completedCount = 0
        for try await event in engine.downloadBatch(requests, maxConcurrent: 3) {
            if case .completed = event.state {
                completedCount += 1
            }
        }

        XCTAssertEqual(completedCount, 10)
        let peak = await httpClient.maxConcurrentObserved
        XCTAssertLessThanOrEqual(peak, 3)
        XCTAssertGreaterThanOrEqual(peak, 2)
    }

    func testCooperativeCancellationMidBatchStopsRemainingDownloads() async throws {
        let httpClient = DownloadMockHTTPClient(delayNanoseconds: 60_000_000) { _ in
            HTTPResponse(statusCode: 200, data: Data("chunk".utf8))
        }
        let engine = makeEngine(httpClient: httpClient)

        let requests: [DownloadRequest] = (0..<8).map { index in
            DownloadRequest(
                title: "cancel-\(index)",
                subtitle: "Cancel Test",
                category: .asset,
                url: URL(string: "https://example.test/cancel/\(index)")!,
                destinationURL: paths.assetObjectsDirectory.appendingPathComponent("cancel-\(index)"),
                expectedSHA1: SHA1Digest.hex(of: Data("chunk".utf8)),
                expectedSize: 5
            )
        }

        let consumer = Task<Void, Error> {
            var seenCompleted = 0
            for try await event in engine.downloadBatch(requests, maxConcurrent: 2) {
                if case .completed = event.state {
                    seenCompleted += 1
                    if seenCompleted >= 2 {
                        break
                    }
                }
            }
        }

        try await consumer.value
        try await Task.sleep(nanoseconds: 50_000_000)

        let totalRequests = await httpClient.totalRequestCount()
        XCTAssertLessThan(totalRequests, requests.count)
        XCTAssertTrue(stagingPartFiles().isEmpty)
    }

    func testSimultaneousDuplicateDestinationDeduplicatesNetworkDownload() async throws {
        let payload = Data("shared-library-bytes".utf8)
        let sha1 = SHA1Digest.hex(of: payload)
        let url = URL(string: "https://example.test/shared.jar")!
        let destination = paths.librariesDirectory.appendingPathComponent("shared.jar")

        let httpClient = DownloadMockHTTPClient(delayNanoseconds: 40_000_000) { _ in
            HTTPResponse(statusCode: 200, data: payload)
        }
        let engine = makeEngine(httpClient: httpClient)

        let req1 = DownloadRequest(
            title: "shared.jar",
            subtitle: "First",
            category: .library,
            url: url,
            destinationURL: destination,
            expectedSHA1: sha1,
            expectedSize: payload.count
        )
        let req2 = DownloadRequest(
            title: "shared.jar",
            subtitle: "Second",
            category: .library,
            url: url,
            destinationURL: destination,
            expectedSHA1: sha1,
            expectedSize: payload.count
        )

        async let first = engine.download(req1)
        async let second = engine.download(req2)
        let results = try await [first, second]

        XCTAssertEqual(results.count, 2)
        XCTAssertEqual(results[0].sha1, sha1)
        XCTAssertEqual(results[1].sha1, sha1)
        let count = await httpClient.requestCount(for: url)
        XCTAssertEqual(count, 1)
    }

    func testFailedDownloadIsNotReusedBySubsequentRetryForSameDestination() async throws {
        let payload = Data("eventually-available".utf8)
        let sha1 = SHA1Digest.hex(of: payload)
        let url = URL(string: "https://example.test/flaky.jar")!
        let destination = paths.librariesDirectory.appendingPathComponent("com/example/flaky/1.0/flaky-1.0.jar")

        let httpClient = DownloadMockHTTPClient { attempt in
            attempt == 1 ? HTTPResponse(statusCode: 404, data: Data()) : HTTPResponse(statusCode: 200, data: payload)
        }
        let engine = makeEngine(httpClient: httpClient)
        let request = DownloadRequest(
            title: "flaky.jar",
            subtitle: "Library",
            category: .library,
            url: url,
            destinationURL: destination,
            expectedSHA1: sha1,
            expectedSize: payload.count
        )

        do {
            _ = try await engine.download(request)
            XCTFail("Expected the first attempt to fail with HTTP 404")
        } catch DownloadError.httpStatus(_, let statusCode) {
            XCTAssertEqual(statusCode, 404)
        }

        let result = try await engine.download(request)

        XCTAssertFalse(result.wasCacheHit)
        XCTAssertEqual(try Data(contentsOf: destination), payload)
        let count = await httpClient.requestCount(for: url)
        XCTAssertEqual(count, 2, "A retry must perform a fresh network request instead of replaying the cached failure.")
    }

    func testFallbackMirrorIsFetchedAfterPrimaryMirrorFailsForSameDestination() async throws {
        let payload = Data("mirror-payload".utf8)
        let sha1 = SHA1Digest.hex(of: payload)
        let primaryURL = URL(string: "https://primary.example.test/mod.jar")!
        let mirrorURL = URL(string: "https://mirror.example.test/mod.jar")!
        let destination = tempRootURL.appendingPathComponent("instances/pack/minecraft/mods/mod.jar")

        let httpClient = DownloadMockHTTPClient { url, _ in
            url.host == "primary.example.test"
                ? HTTPResponse(statusCode: 404, data: Data())
                : HTTPResponse(statusCode: 200, data: payload)
        }
        let engine = makeEngine(httpClient: httpClient)

        func request(from url: URL) -> DownloadRequest {
            DownloadRequest(
                title: "mod.jar",
                subtitle: "Modpack",
                category: .modpack,
                url: url,
                destinationURL: destination,
                expectedSHA1: sha1,
                expectedSize: payload.count
            )
        }

        await XCTAssertThrowsErrorAsync(try await engine.download(request(from: primaryURL)))
        let result = try await engine.download(request(from: mirrorURL))

        XCTAssertEqual(result.request.url, mirrorURL)
        XCTAssertEqual(try Data(contentsOf: destination), payload)
        let mirrorCount = await httpClient.requestCount(for: mirrorURL)
        XCTAssertEqual(mirrorCount, 1)
    }

    func testCancelledWaiterReturnsImmediatelyWhileSharedTransferFinishesForOthers() async throws {
        let payload = Data("shared-slow-payload".utf8)
        let sha1 = SHA1Digest.hex(of: payload)
        let url = URL(string: "https://example.test/slow.jar")!
        let destination = paths.librariesDirectory.appendingPathComponent("com/example/slow/1.0/slow-1.0.jar")

        let httpClient = DownloadMockHTTPClient(delayNanoseconds: 400_000_000) { _ in
            HTTPResponse(statusCode: 200, data: payload)
        }
        let engine = makeEngine(httpClient: httpClient)
        let request = DownloadRequest(
            title: "slow.jar",
            subtitle: "Library",
            category: .library,
            url: url,
            destinationURL: destination,
            expectedSHA1: sha1,
            expectedSize: payload.count
        )

        let survivor = Task { try await engine.download(request) }
        let cancelled = Task { try await engine.download(request) }
        try await Task.sleep(nanoseconds: 50_000_000)

        let cancelStart = ContinuousClock.now
        cancelled.cancel()
        do {
            _ = try await cancelled.value
            XCTFail("Expected the cancelled waiter to throw")
        } catch is CancellationError {
            XCTAssertLessThan(
                ContinuousClock.now - cancelStart,
                .milliseconds(200),
                "A cancelled waiter must not wait for the shared transfer to finish."
            )
        }

        let result = try await survivor.value
        XCTAssertEqual(result.sha1, sha1)
        XCTAssertEqual(try Data(contentsOf: destination), payload)
        let count = await httpClient.requestCount(for: url)
        XCTAssertEqual(count, 1)
    }

    // MARK: - Helpers

    private func XCTAssertThrowsErrorAsync<T>(
        _ expression: @autoclosure () async throws -> T,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            _ = try await expression()
            XCTFail("Expected an error to be thrown", file: file, line: line)
        } catch {}
    }

    private func makeEngine(
        httpClient: DownloadMockHTTPClient,
        maxTransientRetries: Int = 2,
        maxChecksumRetries: Int = 1
    ) -> DownloadEngine {
        DownloadEngine(
            httpClient: httpClient,
            paths: paths,
            logger: SilentLogger(),
            maxTransientRetries: maxTransientRetries,
            maxChecksumRetries: maxChecksumRetries,
            baseRetryDelayNanoseconds: 1_000_000
        )
    }

    private func stagingPartFiles() -> [URL] {
        guard FileManager.default.fileExists(atPath: paths.stagingDirectory.path),
              let entries = try? FileManager.default.contentsOfDirectory(
                  at: paths.stagingDirectory,
                  includingPropertiesForKeys: nil
              ) else {
            return []
        }
        return entries.filter { $0.pathExtension == "part" }
    }
}

private actor DownloadMockHTTPClient: HTTPClient {
    private let delayNanoseconds: UInt64
    private let handler: @Sendable (URL, Int) throws -> HTTPResponse
    private var countsByURL: [URL: Int] = [:]
    private var totalCount: Int = 0
    private var activeCount: Int = 0
    private(set) var maxConcurrentObserved: Int = 0

    init(
        delayNanoseconds: UInt64 = 0,
        handler: @escaping @Sendable (Int) throws -> HTTPResponse
    ) {
        self.delayNanoseconds = delayNanoseconds
        self.handler = { _, attempt in try handler(attempt) }
    }

    /// Creates a mock whose responses depend on the requested URL (for mirror fallback scenarios).
    init(
        delayNanoseconds: UInt64 = 0,
        urlHandler: @escaping @Sendable (URL, Int) throws -> HTTPResponse
    ) {
        self.delayNanoseconds = delayNanoseconds
        self.handler = urlHandler
    }

    func data(for request: HTTPRequest) async throws -> HTTPResponse {
        activeCount += 1
        maxConcurrentObserved = max(maxConcurrentObserved, activeCount)
        defer { activeCount -= 1 }

        totalCount += 1
        let attempt = (countsByURL[request.url] ?? 0) + 1
        countsByURL[request.url] = attempt

        if delayNanoseconds > 0 {
            try await Task.sleep(nanoseconds: delayNanoseconds)
        }
        try Task.checkCancellation()
        return try handler(request.url, attempt)
    }

    func requestCount(for url: URL) -> Int {
        countsByURL[url] ?? 0
    }

    func totalRequestCount() -> Int {
        totalCount
    }
}
