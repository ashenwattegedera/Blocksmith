import XCTest
@testable import BlocksmithInfrastructure
@testable import BlocksmithDomain

final class KeychainTokenStoreTests: XCTestCase {
    func testSaveLoadOverwriteAndDeleteTokensInKeychain() async throws {
        let testService = "com.blocksmith.launcher.auth.tests.\(UUID().uuidString)"
        let store = KeychainTokenStore(serviceName: testService)
        let accountID = UUID()

        addTeardownBlock {
            try? await store.deleteTokens(for: accountID)
        }

        let initialLoad = try await store.loadTokens(for: accountID)
        XCTAssertNil(initialLoad)

        let expiry1 = Date(timeIntervalSince1970: 1_764_500_000)
        let bundle1 = AccountTokenBundle(
            microsoftRefreshToken: "refresh-token-v1",
            minecraftAccessToken: "mc-access-token-v1",
            minecraftTokenExpiresAt: expiry1,
            xuid: "2535400001"
        )
        try await store.saveTokens(bundle1, for: accountID)

        let loaded1 = try await store.loadTokens(for: accountID)
        XCTAssertEqual(loaded1, bundle1)

        let expiry2 = Date(timeIntervalSince1970: 1_764_600_000)
        let bundle2 = AccountTokenBundle(
            microsoftRefreshToken: "refresh-token-v2",
            minecraftAccessToken: "mc-access-token-v2",
            minecraftTokenExpiresAt: expiry2,
            xuid: "2535400001"
        )
        try await store.saveTokens(bundle2, for: accountID)

        let loaded2 = try await store.loadTokens(for: accountID)
        XCTAssertEqual(loaded2, bundle2)

        try await store.deleteTokens(for: accountID)
        let loadedAfterDelete = try await store.loadTokens(for: accountID)
        XCTAssertNil(loadedAfterDelete)

        // Deleting an already absent item should succeed idempotently.
        try await store.deleteTokens(for: accountID)
    }
}
