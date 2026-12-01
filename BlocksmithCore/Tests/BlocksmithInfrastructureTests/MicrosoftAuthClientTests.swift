import XCTest
@testable import BlocksmithInfrastructure
@testable import BlocksmithDomain

final class MicrosoftAuthClientTests: XCTestCase {
    func testMakeAuthorizationRequestRequiresConfiguredClientID() throws {
        let client = MicrosoftAuthClient(
            httpClient: MockAuthHTTPClient(routes: []),
            configuration: OAuthConfiguration(clientID: "   "),
            logger: RecordingAuthLogger()
        )

        XCTAssertThrowsError(try client.makeAuthorizationRequest()) { error in
            XCTAssertEqual(error as? AccountError, .oauthNotConfigured)
        }
    }

    func testMakeAuthorizationRequestBuildsPKCES256URL() throws {
        let client = MicrosoftAuthClient(
            httpClient: MockAuthHTTPClient(routes: []),
            configuration: OAuthConfiguration(clientID: "client-id-123"),
            logger: RecordingAuthLogger()
        )

        let request = try client.makeAuthorizationRequest()
        let components = try XCTUnwrap(URLComponents(url: request.authorizationURL, resolvingAgainstBaseURL: false))
        let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })

        XCTAssertEqual(query["client_id"], "client-id-123")
        XCTAssertEqual(query["response_type"], "code")
        XCTAssertEqual(query["code_challenge_method"], "S256")
        XCTAssertEqual(query["code_challenge"], request.codeChallenge)
        XCTAssertEqual(query["state"], request.state)
        XCTAssertFalse(request.codeVerifier.isEmpty)
        XCTAssertNotEqual(request.codeVerifier, request.codeChallenge)
        XCTAssertFalse(String(describing: request).contains(request.codeVerifier))
    }

    func testFullTokenExchangeChainAndZeroTokensInLogsAudit() async throws {
        let fixedNow = Date(timeIntervalSince1970: 1_764_500_000)
        let secrets = [
            "oauth-code-secret+with=chars",
            "pkce-verifier-secret",
            "ms-access-secret",
            "ms-refresh-secret",
            "xbl-secret",
            "xsts-secret",
            "mc-access-secret",
        ]

        let httpClient = MockAuthHTTPClient(routes: [
            .init(host: "login.microsoftonline.com") { request in
                XCTAssertEqual(request.method, "POST")
                let bodyText = String(data: request.body ?? Data(), encoding: .utf8) ?? ""
                XCTAssertTrue(bodyText.contains("code=oauth-code-secret%2Bwith%3Dchars"))
                XCTAssertTrue(bodyText.contains("code_verifier=pkce-verifier-secret"))
                return HTTPResponse(
                    statusCode: 200,
                    data: Data("""
                    {
                      "token_type": "Bearer",
                      "expires_in": 3600,
                      "access_token": "ms-access-secret",
                      "refresh_token": "ms-refresh-secret"
                    }
                    """.utf8)
                )
            },
            .init(host: "user.auth.xboxlive.com") { request in
                XCTAssertEqual(request.method, "POST")
                let json = try JSONSerialization.jsonObject(with: request.body ?? Data()) as? [String: Any]
                let props = json?["Properties"] as? [String: Any]
                XCTAssertEqual(props?["RpsTicket"] as? String, "d=ms-access-secret")
                return HTTPResponse(
                    statusCode: 200,
                    data: Data("""
                    {
                      "Token": "xbl-secret",
                      "DisplayClaims": { "xui": [{ "uhs": "user-hash-42" }] }
                    }
                    """.utf8)
                )
            },
            .init(host: "xsts.auth.xboxlive.com") { request in
                XCTAssertEqual(request.method, "POST")
                let json = try JSONSerialization.jsonObject(with: request.body ?? Data()) as? [String: Any]
                let props = json?["Properties"] as? [String: Any]
                XCTAssertEqual(props?["UserTokens"] as? [String], ["xbl-secret"])
                return HTTPResponse(
                    statusCode: 200,
                    data: Data("""
                    {
                      "Token": "xsts-secret",
                      "DisplayClaims": { "xui": [{ "uhs": "user-hash-42", "xid": "2535400099" }] }
                    }
                    """.utf8)
                )
            },
            .init(urlPrefix: "https://api.minecraftservices.com/authentication/login_with_xbox") { request in
                XCTAssertEqual(request.method, "POST")
                let json = try JSONSerialization.jsonObject(with: request.body ?? Data()) as? [String: Any]
                XCTAssertEqual(json?["identityToken"] as? String, "XBL3.0 x=user-hash-42;xsts-secret")
                return HTTPResponse(
                    statusCode: 200,
                    data: Data("""
                    {
                      "username": "ignored",
                      "access_token": "mc-access-secret",
                      "expires_in": 86400
                    }
                    """.utf8)
                )
            },
            .init(urlPrefix: "https://api.minecraftservices.com/entitlements/mcstore") { request in
                XCTAssertEqual(request.method, "GET")
                XCTAssertEqual(request.headers["Authorization"], "Bearer mc-access-secret")
                return HTTPResponse(
                    statusCode: 200,
                    data: Data("""
                    {
                      "items": [
                        { "name": "product_minecraft" },
                        { "name": "game_minecraft" }
                      ]
                    }
                    """.utf8)
                )
            },
            .init(urlPrefix: "https://api.minecraftservices.com/minecraft/profile") { request in
                XCTAssertEqual(request.method, "GET")
                XCTAssertEqual(request.headers["Authorization"], "Bearer mc-access-secret")
                return HTTPResponse(
                    statusCode: 200,
                    data: Data("""
                    {
                      "id": "069a79f444e94726a5befca90e38aaf5",
                      "name": "BlocksmithHero",
                      "skins": [
                        { "state": "ACTIVE", "url": "https://textures.minecraft.net/texture/sample" }
                      ]
                    }
                    """.utf8)
                )
            },
        ])

        let logger = RecordingAuthLogger()
        let client = MicrosoftAuthClient(
            httpClient: httpClient,
            configuration: OAuthConfiguration(clientID: "test-client-id"),
            logger: logger,
            now: { fixedNow }
        )

        let session = try await client.exchangeAuthorizationCode(
            "oauth-code-secret+with=chars",
            codeVerifier: "pkce-verifier-secret",
            existingAccountID: nil
        )

        XCTAssertEqual(session.account.username, "BlocksmithHero")
        XCTAssertEqual(session.account.minecraftUUID, "069a79f444e94726a5befca90e38aaf5")
        XCTAssertEqual(session.account.xuid, "2535400099")
        XCTAssertEqual(session.account.skinURL?.absoluteString, "https://textures.minecraft.net/texture/sample")
        XCTAssertEqual(session.account.tokenExpiresAt, fixedNow.addingTimeInterval(86400))
        XCTAssertEqual(session.tokens.microsoftRefreshToken, "ms-refresh-secret")
        XCTAssertEqual(session.tokens.minecraftAccessToken, "mc-access-secret")
        XCTAssertEqual(session.tokens.xuid, "2535400099")

        // Zero-token-in-logs audit
        let loggedMessages = logger.allMessages()
        XCTAssertFalse(loggedMessages.isEmpty)
        for message in loggedMessages {
            for secret in secrets {
                XCTAssertFalse(message.contains(secret), "Secret leaked into logs: \(secret)")
            }
        }
    }

    func testXSTSErrorCode2148916233MapsToFriendlyNoXboxProfileError() async {
        let httpClient = MockAuthHTTPClient(routes: [
            .init(host: "login.microsoftonline.com") { _ in
                HTTPResponse(
                    statusCode: 200,
                    data: Data(#"{"access_token":"ms-tok","refresh_token":"ms-ref","expires_in":3600}"#.utf8)
                )
            },
            .init(host: "user.auth.xboxlive.com") { _ in
                HTTPResponse(
                    statusCode: 200,
                    data: Data(#"{"Token":"xbl-tok","DisplayClaims":{"xui":[{"uhs":"uhs1"}]}}"#.utf8)
                )
            },
            .init(host: "xsts.auth.xboxlive.com") { _ in
                HTTPResponse(
                    statusCode: 401,
                    data: Data(#"{"XErr":2148916233,"Message":"No Xbox Live account"}"#.utf8)
                )
            },
        ])

        let client = MicrosoftAuthClient(
            httpClient: httpClient,
            configuration: OAuthConfiguration(clientID: "test-client-id"),
            logger: RecordingAuthLogger()
        )

        do {
            _ = try await client.exchangeAuthorizationCode("code", codeVerifier: "verifier", existingAccountID: nil)
            XCTFail("Expected xboxAuthFailed")
        } catch let AccountError.xboxAuthFailed(code, message) {
            XCTAssertEqual(code, XboxAuthErrorCode.noXboxProfile)
            XCTAssertTrue(message.contains("xbox.com"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testEmptyMinecraftEntitlementThrowsMinecraftNotOwned() async {
        let httpClient = MockAuthHTTPClient(routes: [
            .init(host: "login.microsoftonline.com") { _ in
                HTTPResponse(
                    statusCode: 200,
                    data: Data(#"{"access_token":"ms-tok","refresh_token":"ms-ref","expires_in":3600}"#.utf8)
                )
            },
            .init(host: "user.auth.xboxlive.com") { _ in
                HTTPResponse(
                    statusCode: 200,
                    data: Data(#"{"Token":"xbl-tok","DisplayClaims":{"xui":[{"uhs":"uhs1"}]}}"#.utf8)
                )
            },
            .init(host: "xsts.auth.xboxlive.com") { _ in
                HTTPResponse(
                    statusCode: 200,
                    data: Data(#"{"Token":"xsts-tok","DisplayClaims":{"xui":[{"uhs":"uhs1"}]}}"#.utf8)
                )
            },
            .init(urlPrefix: "https://api.minecraftservices.com/authentication/login_with_xbox") { _ in
                HTTPResponse(
                    statusCode: 200,
                    data: Data(#"{"access_token":"mc-tok","expires_in":86400}"#.utf8)
                )
            },
            .init(urlPrefix: "https://api.minecraftservices.com/entitlements/mcstore") { _ in
                HTTPResponse(statusCode: 200, data: Data(#"{"items":[]}"#.utf8))
            },
        ])

        let client = MicrosoftAuthClient(
            httpClient: httpClient,
            configuration: OAuthConfiguration(clientID: "test-client-id"),
            logger: RecordingAuthLogger()
        )

        do {
            _ = try await client.exchangeAuthorizationCode("code", codeVerifier: "verifier", existingAccountID: nil)
            XCTFail("Expected minecraftNotOwned")
        } catch let error as AccountError {
            XCTAssertEqual(error, .minecraftNotOwned)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testRefreshSessionPreservesRefreshTokenWhenNotRotated() async throws {
        let accountID = UUID()
        let fixedNow = Date(timeIntervalSince1970: 1_764_600_000)
        let httpClient = MockAuthHTTPClient(routes: [
            .init(host: "login.microsoftonline.com") { request in
                let bodyText = String(data: request.body ?? Data(), encoding: .utf8) ?? ""
                XCTAssertTrue(bodyText.contains("grant_type=refresh_token"))
                XCTAssertTrue(bodyText.contains("refresh_token=existing-refresh-token"))
                return HTTPResponse(
                    statusCode: 200,
                    data: Data(#"{"access_token":"ms-refreshed-tok","expires_in":3600}"#.utf8)
                )
            },
            .init(host: "user.auth.xboxlive.com") { _ in
                HTTPResponse(
                    statusCode: 200,
                    data: Data(#"{"Token":"xbl-tok","DisplayClaims":{"xui":[{"uhs":"uhs1"}]}}"#.utf8)
                )
            },
            .init(host: "xsts.auth.xboxlive.com") { _ in
                HTTPResponse(
                    statusCode: 200,
                    data: Data(#"{"Token":"xsts-tok","DisplayClaims":{"xui":[{"uhs":"uhs1"}]}}"#.utf8)
                )
            },
            .init(urlPrefix: "https://api.minecraftservices.com/authentication/login_with_xbox") { _ in
                HTTPResponse(
                    statusCode: 200,
                    data: Data(#"{"access_token":"mc-refreshed-tok","expires_in":86400}"#.utf8)
                )
            },
            .init(urlPrefix: "https://api.minecraftservices.com/entitlements/mcstore") { _ in
                HTTPResponse(statusCode: 200, data: Data(#"{"items":[{"name":"game_minecraft"}]}"#.utf8))
            },
            .init(urlPrefix: "https://api.minecraftservices.com/minecraft/profile") { _ in
                HTTPResponse(
                    statusCode: 200,
                    data: Data(#"{"id":"069a79f444e94726a5befca90e38aaf5","name":"UpdatedName"}"#.utf8)
                )
            },
        ])

        let client = MicrosoftAuthClient(
            httpClient: httpClient,
            configuration: OAuthConfiguration(clientID: "test-client-id"),
            logger: RecordingAuthLogger(),
            now: { fixedNow }
        )

        let session = try await client.refreshSession(refreshToken: "existing-refresh-token", existingAccountID: accountID)
        XCTAssertEqual(session.account.id, accountID)
        XCTAssertEqual(session.account.username, "UpdatedName")
        XCTAssertEqual(session.tokens.microsoftRefreshToken, "existing-refresh-token")
        XCTAssertEqual(session.tokens.minecraftAccessToken, "mc-refreshed-tok")
    }
}

private final class MockAuthHTTPClient: HTTPClient, @unchecked Sendable {
    struct Route: @unchecked Sendable {
        let matches: (URL) -> Bool
        let handler: (HTTPRequest) throws -> HTTPResponse

        init(host: String, handler: @escaping (HTTPRequest) throws -> HTTPResponse) {
            self.matches = { $0.host == host }
            self.handler = handler
        }

        init(urlPrefix: String, handler: @escaping (HTTPRequest) throws -> HTTPResponse) {
            self.matches = { $0.absoluteString.hasPrefix(urlPrefix) }
            self.handler = handler
        }
    }

    private let routes: [Route]

    init(routes: [Route]) {
        self.routes = routes
    }

    func data(for request: HTTPRequest) async throws -> HTTPResponse {
        for route in routes where route.matches(request.url) {
            return try route.handler(request)
        }
        throw AccountError.invalidResponse(stage: "MockHTTPClient", reason: "No route for \(request.url.absoluteString)")
    }
}

private final class RecordingAuthLogger: AppLogging, @unchecked Sendable {
    private let lock = NSLock()
    private var messages: [String] = []

    func debug(_ message: String, category: LogCategory) { record(message) }
    func info(_ message: String, category: LogCategory) { record(message) }
    func warning(_ message: String, category: LogCategory) { record(message) }
    func error(_ message: String, category: LogCategory) { record(message) }

    func allMessages() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return messages
    }

    private func record(_ message: String) {
        lock.lock()
        messages.append(message)
        lock.unlock()
    }
}
