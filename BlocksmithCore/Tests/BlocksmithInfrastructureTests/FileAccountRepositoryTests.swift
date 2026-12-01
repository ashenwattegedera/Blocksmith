import XCTest
@testable import BlocksmithInfrastructure
@testable import BlocksmithDomain

final class FileAccountRepositoryTests: XCTestCase {
    private var rootURL: URL!

    override func setUpWithError() throws {
        rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("BlocksmithAccountRepoTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let rootURL {
            try? FileManager.default.removeItem(at: rootURL)
        }
    }

    func testLoadReturnsEmptyWhenAccountsFileDoesNotExist() async throws {
        let repository = FileAccountRepository(paths: StoragePaths(rootURL: rootURL))
        let doc = try await repository.loadStore()
        XCTAssertEqual(doc, .empty)
    }

    func testSaveAndLoadRoundTripContainsZeroTokensInJSON() async throws {
        let paths = StoragePaths(rootURL: rootURL)
        let repository = FileAccountRepository(paths: paths)
        let now = Date(timeIntervalSince1970: 1_764_500_000)
        let account = MinecraftAccount(
            id: UUID(),
            minecraftUUID: "069a79f444e94726a5befca90e38aaf5",
            username: "BlocksmithTester",
            xuid: "2535400001",
            lastAuthenticatedAt: now,
            tokenExpiresAt: now.addingTimeInterval(3600)
        )
        let doc = AccountsStoreDocument(activeAccountID: account.id, accounts: [account])

        try await repository.saveStore(doc)
        let reloaded = try await repository.loadStore()
        XCTAssertEqual(reloaded, doc)

        let rawJSON = try String(contentsOf: paths.accountsFileURL, encoding: .utf8)
        XCTAssertTrue(rawJSON.contains("\"schemaVersion\" : 1"))
        XCTAssertFalse(rawJSON.contains("refreshToken"))
        XCTAssertFalse(rawJSON.contains("microsoftRefreshToken"))
        XCTAssertFalse(rawJSON.contains("minecraftAccessToken"))
        XCTAssertFalse(rawJSON.contains("accessToken"))
    }

    func testLoadRejectsUnsupportedFutureSchemaVersion() async throws {
        let paths = StoragePaths(rootURL: rootURL)
        try FileManager.default.createDirectory(at: paths.configDirectory, withIntermediateDirectories: true)
        let futureJSON = Data(#"{"schemaVersion":99,"activeAccountID":null,"accounts":[]}"#.utf8)
        try futureJSON.write(to: paths.accountsFileURL)

        let repository = FileAccountRepository(paths: paths)
        do {
            _ = try await repository.loadStore()
            XCTFail("Expected unsupportedSchemaVersion")
        } catch let StorageError.unsupportedSchemaVersion(found, supported) {
            XCTAssertEqual(found, 99)
            XCTAssertEqual(supported, AccountsStoreDocument.currentSchemaVersion)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
