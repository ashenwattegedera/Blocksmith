import XCTest
@testable import BlocksmithDomain

final class AuthenticationDomainTests: XCTestCase {
    func testValidateCallbackURLReturnsCodeWhenStateMatches() throws {
        let callback = URL(string: "blocksmith://auth/callback?code=sample-auth-code&state=expected-state")!
        let code = try OAuthAuthorizationRequest.validateCallbackURL(callback, expectedState: "expected-state")
        XCTAssertEqual(code, "sample-auth-code")
    }

    func testValidateCallbackURLRejectsStateMismatchAndMissingCodeAndErrors() {
        let mismatched = URL(string: "blocksmith://auth/callback?code=abc&state=wrong")!
        XCTAssertThrowsError(try OAuthAuthorizationRequest.validateCallbackURL(mismatched, expectedState: "expected")) { error in
            XCTAssertEqual(error as? AccountError, .stateMismatch)
        }

        let missingCode = URL(string: "blocksmith://auth/callback?state=expected")!
        XCTAssertThrowsError(try OAuthAuthorizationRequest.validateCallbackURL(missingCode, expectedState: "expected")) { error in
            XCTAssertEqual(error as? AccountError, .missingAuthorizationCode)
        }

        let cancelled = URL(string: "blocksmith://auth/callback?error=access_denied&error_description=User%20denied")!
        XCTAssertThrowsError(try OAuthAuthorizationRequest.validateCallbackURL(cancelled, expectedState: "expected")) { error in
            XCTAssertEqual(error as? AccountError, .userCancelled)
        }

        let serverError = URL(string: "blocksmith://auth/callback?error=server_error&error_description=Temporary%20outage")!
        XCTAssertThrowsError(try OAuthAuthorizationRequest.validateCallbackURL(serverError, expectedState: "expected")) { error in
            XCTAssertEqual(error as? AccountError, .oauthError(code: "server_error", description: "Temporary outage"))
        }
    }

    func testXboxAuthErrorCodeMappingProvidesFriendlyMessages() {
        XCTAssertTrue(
            XboxAuthErrorCode.userMessage(for: XboxAuthErrorCode.noXboxProfile, fallback: nil)
                .contains("xbox.com")
        )
        XCTAssertTrue(
            XboxAuthErrorCode.userMessage(for: XboxAuthErrorCode.regionUnavailable, fallback: nil)
                .contains("region")
        )
        XCTAssertTrue(
            XboxAuthErrorCode.userMessage(for: XboxAuthErrorCode.underageAccount, fallback: nil)
                .contains("Family")
        )
        XCTAssertEqual(
            XboxAuthErrorCode.userMessage(for: 999999, fallback: "Custom XSTS problem"),
            "Custom XSTS problem (Xbox error 999999)."
        )
    }

    func testMinecraftAccountFormattingExpiryAndStoreRoundTrip() throws {
        let now = Date(timeIntervalSince1970: 1_764_500_000)
        let account = MinecraftAccount(
            id: UUID(uuidString: "3A4F1020-7B11-4A12-90F4-7E12C9B00112")!,
            minecraftUUID: "069a79f444e94726a5befca90e38aaf5",
            username: "BlocksmithPlayer",
            xuid: "2535400000000001",
            lastAuthenticatedAt: now,
            tokenExpiresAt: now.addingTimeInterval(240)
        )

        XCTAssertEqual(account.formattedMinecraftUUID, "069a79f4-44e9-4726-a5be-fca90e38aaf5")
        XCTAssertFalse(account.isTokenExpired(now: now))
        XCTAssertTrue(account.needsRefresh(now: now, leeway: 300))
        XCTAssertFalse(account.needsRefresh(now: now, leeway: 120))
        XCTAssertTrue(account.isTokenExpired(now: now.addingTimeInterval(240)))

        let doc = AccountsStoreDocument(activeAccountID: account.id, accounts: [account])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(doc)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(AccountsStoreDocument.self, from: data)
        XCTAssertEqual(decoded, doc)
    }

    func testTokenBundleAndSessionRedactSecretsInDescriptions() {
        let bundle = AccountTokenBundle(
            microsoftRefreshToken: "ms-refresh-super-secret",
            minecraftAccessToken: "mc-access-super-secret",
            minecraftTokenExpiresAt: Date(),
            xuid: "123456"
        )
        let account = MinecraftAccount(
            minecraftUUID: "069a79f444e94726a5befca90e38aaf5",
            username: "Player",
            tokenExpiresAt: Date()
        )
        let session = AuthenticatedSession(account: account, tokens: bundle)

        let descriptions = [
            String(describing: bundle),
            String(reflecting: bundle),
            String(describing: session),
            String(reflecting: session),
        ]

        for text in descriptions {
            XCTAssertFalse(text.contains("ms-refresh-super-secret"))
            XCTAssertFalse(text.contains("mc-access-super-secret"))
            XCTAssertTrue(text.contains("<redacted>"))
        }
    }
}
