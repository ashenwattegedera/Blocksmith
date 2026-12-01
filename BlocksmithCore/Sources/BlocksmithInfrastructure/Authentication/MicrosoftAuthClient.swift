import Foundation
import BlocksmithDomain

/// Executes Microsoft OAuth 2.0 + PKCE authentication and the Xbox Live / XSTS / Minecraft token chain.
public final class MicrosoftAuthClient: MinecraftAuthService, Sendable {
    public let configuration: OAuthConfiguration
    private let httpClient: HTTPClient
    private let logger: AppLogging
    private let now: @Sendable () -> Date

    public init(
        httpClient: HTTPClient,
        configuration: OAuthConfiguration,
        logger: AppLogging,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.httpClient = httpClient
        self.configuration = configuration
        self.logger = logger
        self.now = now
    }

    public func makeAuthorizationRequest() throws -> OAuthAuthorizationRequest {
        guard configuration.isConfigured else {
            throw AccountError.oauthNotConfigured
        }

        let state = try PKCEHelper.generateRandomURLSafeToken(byteCount: 24)
        let codeVerifier = try PKCEHelper.generateRandomURLSafeToken(byteCount: 48)
        let codeChallenge = PKCEHelper.codeChallengeS256(for: codeVerifier)

        guard var components = URLComponents(url: configuration.authorizeEndpoint, resolvingAgainstBaseURL: false) else {
            throw AccountError.invalidResponse(stage: "Authorization URL", reason: "Invalid authorize endpoint URL.")
        }

        components.queryItems = [
            URLQueryItem(name: "client_id", value: configuration.clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: configuration.redirectURI.absoluteString),
            URLQueryItem(name: "scope", value: configuration.scopes.joined(separator: " ")),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "prompt", value: "select_account"),
        ]

        guard let authorizationURL = components.url else {
            throw AccountError.invalidResponse(stage: "Authorization URL", reason: "Unable to compose Microsoft authorize URL.")
        }

        return OAuthAuthorizationRequest(
            authorizationURL: authorizationURL,
            callbackURLScheme: configuration.callbackURLScheme,
            state: state,
            codeVerifier: codeVerifier,
            codeChallenge: codeChallenge
        )
    }

    public func exchangeAuthorizationCode(
        _ code: String,
        codeVerifier: String,
        existingAccountID: UUID?
    ) async throws -> AuthenticatedSession {
        guard configuration.isConfigured else {
            throw AccountError.oauthNotConfigured
        }

        logger.info("Exchanging Microsoft OAuth authorization code.", category: .authentication)
        let tokenResponse = try await requestMicrosoftTokens(parameters: [
            ("client_id", configuration.clientID),
            ("code", code),
            ("redirect_uri", configuration.redirectURI.absoluteString),
            ("grant_type", "authorization_code"),
            ("code_verifier", codeVerifier),
            ("scope", configuration.scopes.joined(separator: " ")),
        ])

        guard let refreshToken = tokenResponse.refreshToken, !refreshToken.isEmpty else {
            throw AccountError.invalidResponse(
                stage: "Microsoft OAuth token exchange",
                reason: "Missing offline_access refresh token."
            )
        }

        return try await completeTokenChain(
            microsoftAccessToken: tokenResponse.accessToken,
            microsoftRefreshToken: refreshToken,
            existingAccountID: existingAccountID
        )
    }

    public func refreshSession(
        refreshToken: String,
        existingAccountID: UUID
    ) async throws -> AuthenticatedSession {
        guard configuration.isConfigured else {
            throw AccountError.oauthNotConfigured
        }

        logger.info("Refreshing Microsoft OAuth session.", category: .authentication)
        let tokenResponse = try await requestMicrosoftTokens(parameters: [
            ("client_id", configuration.clientID),
            ("refresh_token", refreshToken),
            ("grant_type", "refresh_token"),
            ("redirect_uri", configuration.redirectURI.absoluteString),
            ("scope", configuration.scopes.joined(separator: " ")),
        ])

        let nextRefreshToken = (tokenResponse.refreshToken?.isEmpty == false)
            ? tokenResponse.refreshToken!
            : refreshToken

        return try await completeTokenChain(
            microsoftAccessToken: tokenResponse.accessToken,
            microsoftRefreshToken: nextRefreshToken,
            existingAccountID: existingAccountID
        )
    }

    // MARK: - Private Token Chain

    private func completeTokenChain(
        microsoftAccessToken: String,
        microsoftRefreshToken: String,
        existingAccountID: UUID?
    ) async throws -> AuthenticatedSession {
        logger.info("Authenticating with Xbox Live.", category: .authentication)
        let xblResult = try await authenticateXboxLive(microsoftAccessToken: microsoftAccessToken)

        logger.info("Authorizing XSTS session for Minecraft Services.", category: .authentication)
        let xstsResult = try await authorizeXSTS(xblToken: xblResult.token)

        logger.info("Exchanging Xbox XSTS token with Minecraft Services.", category: .authentication)
        let mcAuth = try await loginMinecraftWithXbox(uhs: xstsResult.uhs, xstsToken: xstsResult.token)

        logger.info("Checking Minecraft: Java Edition entitlement.", category: .authentication)
        try await verifyMinecraftEntitlement(minecraftAccessToken: mcAuth.accessToken)

        logger.info("Fetching Minecraft player profile.", category: .authentication)
        let profile = try await fetchMinecraftProfile(minecraftAccessToken: mcAuth.accessToken)

        let authenticatedAt = now()
        let expiresAt = authenticatedAt.addingTimeInterval(TimeInterval(max(60, mcAuth.expiresIn)))
        let accountID = existingAccountID ?? UUID()
        let xuid = xstsResult.xuid ?? ""

        let activeSkinURL = profile.skins?
            .first(where: { $0.state?.uppercased() == "ACTIVE" })?
            .url
            .flatMap(URL.init(string:))

        let account = MinecraftAccount(
            id: accountID,
            minecraftUUID: profile.id,
            username: profile.name,
            accountType: .microsoft,
            xuid: xuid.isEmpty ? nil : xuid,
            skinURL: activeSkinURL,
            lastAuthenticatedAt: authenticatedAt,
            tokenExpiresAt: expiresAt
        )

        let tokens = AccountTokenBundle(
            microsoftRefreshToken: microsoftRefreshToken,
            minecraftAccessToken: mcAuth.accessToken,
            minecraftTokenExpiresAt: expiresAt,
            xuid: xuid
        )

        logger.info("Completed Minecraft authentication for account \(accountID.uuidString).", category: .authentication)
        return AuthenticatedSession(account: account, tokens: tokens)
    }

    private func requestMicrosoftTokens(parameters: [(String, String)]) async throws -> MicrosoftTokenResponse {
        let request = HTTPRequest(
            url: configuration.tokenEndpoint,
            method: "POST",
            headers: [
                "Content-Type": "application/x-www-form-urlencoded",
                "Accept": "application/json",
            ],
            body: Self.formURLEncodedBody(parameters)
        )

        let response = try await httpClient.data(for: request)
        guard (200..<300).contains(response.statusCode) else {
            if let errorPayload = try? JSONDecoder().decode(MicrosoftErrorResponse.self, from: response.data),
               let code = errorPayload.error {
                throw AccountError.oauthError(code: code, description: errorPayload.errorDescription)
            }
            throw AccountError.httpFailure(stage: "Microsoft OAuth token endpoint", statusCode: response.statusCode)
        }

        do {
            let decoded = try JSONDecoder().decode(MicrosoftTokenResponse.self, from: response.data)
            guard !decoded.accessToken.isEmpty else {
                throw AccountError.invalidResponse(stage: "Microsoft OAuth token endpoint", reason: "Empty access_token.")
            }
            return decoded
        } catch let accountError as AccountError {
            throw accountError
        } catch {
            throw AccountError.invalidResponse(stage: "Microsoft OAuth token endpoint", reason: error.localizedDescription)
        }
    }

    private func authenticateXboxLive(microsoftAccessToken: String) async throws -> XboxTokenResult {
        let payload = XboxLiveAuthRequest(
            properties: XboxLiveProperties(
                authMethod: "RPS",
                siteName: "user.auth.xboxlive.com",
                rpsTicket: "d=\(microsoftAccessToken)"
            ),
            relyingParty: "http://auth.xboxlive.com",
            tokenType: "JWT"
        )

        let response = try await postJSON(payload, to: configuration.xboxLiveAuthenticateEndpoint)
        guard (200..<300).contains(response.statusCode) else {
            throw AccountError.httpFailure(stage: "Xbox Live authentication", statusCode: response.statusCode)
        }

        return try decodeXboxTokenResponse(data: response.data, stage: "Xbox Live authentication")
    }

    private func authorizeXSTS(xblToken: String) async throws -> XboxTokenResult {
        let payload = XSTSAuthorizeRequest(
            properties: XSTSProperties(sandboxID: "RETAIL", userTokens: [xblToken]),
            relyingParty: "rp://api.minecraftservices.com/",
            tokenType: "JWT"
        )

        let response = try await postJSON(payload, to: configuration.xstsAuthorizeEndpoint)
        guard (200..<300).contains(response.statusCode) else {
            if let xboxError = try? JSONDecoder().decode(XboxErrorResponse.self, from: response.data),
               let code = xboxError.xErr {
                let message = XboxAuthErrorCode.userMessage(for: code, fallback: xboxError.message)
                throw AccountError.xboxAuthFailed(code: code, message: message)
            }
            throw AccountError.httpFailure(stage: "XSTS authorization", statusCode: response.statusCode)
        }

        return try decodeXboxTokenResponse(data: response.data, stage: "XSTS authorization")
    }

    private func loginMinecraftWithXbox(uhs: String, xstsToken: String) async throws -> MinecraftLoginResponse {
        let payload = MinecraftXboxLoginRequest(identityToken: "XBL3.0 x=\(uhs);\(xstsToken)")
        let response = try await postJSON(payload, to: configuration.minecraftLoginEndpoint)
        guard (200..<300).contains(response.statusCode) else {
            throw AccountError.httpFailure(stage: "Minecraft Services login", statusCode: response.statusCode)
        }

        do {
            let decoded = try JSONDecoder().decode(MinecraftLoginResponse.self, from: response.data)
            guard !decoded.accessToken.isEmpty else {
                throw AccountError.invalidResponse(stage: "Minecraft Services login", reason: "Empty access_token.")
            }
            return decoded
        } catch let accountError as AccountError {
            throw accountError
        } catch {
            throw AccountError.invalidResponse(stage: "Minecraft Services login", reason: error.localizedDescription)
        }
    }

    private func verifyMinecraftEntitlement(minecraftAccessToken: String) async throws {
        let request = HTTPRequest(
            url: configuration.minecraftEntitlementsEndpoint,
            method: "GET",
            headers: [
                "Authorization": "Bearer \(minecraftAccessToken)",
                "Accept": "application/json",
            ]
        )

        let response = try await httpClient.data(for: request)
        guard (200..<300).contains(response.statusCode) else {
            throw AccountError.httpFailure(stage: "Minecraft entitlement check", statusCode: response.statusCode)
        }

        let decoded: MinecraftEntitlementsResponse
        do {
            decoded = try JSONDecoder().decode(MinecraftEntitlementsResponse.self, from: response.data)
        } catch {
            throw AccountError.invalidResponse(stage: "Minecraft entitlement check", reason: error.localizedDescription)
        }

        let ownsJavaEdition = decoded.items.contains {
            $0.name == "product_minecraft" || $0.name == "game_minecraft"
        }
        guard ownsJavaEdition else {
            throw AccountError.minecraftNotOwned
        }
    }

    private func fetchMinecraftProfile(minecraftAccessToken: String) async throws -> MinecraftProfileResponse {
        let request = HTTPRequest(
            url: configuration.minecraftProfileEndpoint,
            method: "GET",
            headers: [
                "Authorization": "Bearer \(minecraftAccessToken)",
                "Accept": "application/json",
            ]
        )

        let response = try await httpClient.data(for: request)
        if response.statusCode == 404 {
            throw AccountError.minecraftNotOwned
        }
        guard (200..<300).contains(response.statusCode) else {
            throw AccountError.httpFailure(stage: "Minecraft profile fetch", statusCode: response.statusCode)
        }

        do {
            let profile = try JSONDecoder().decode(MinecraftProfileResponse.self, from: response.data)
            guard !profile.id.isEmpty, !profile.name.isEmpty else {
                throw AccountError.invalidResponse(stage: "Minecraft profile fetch", reason: "Missing id or name.")
            }
            return profile
        } catch let accountError as AccountError {
            throw accountError
        } catch {
            throw AccountError.invalidResponse(stage: "Minecraft profile fetch", reason: error.localizedDescription)
        }
    }

    private func postJSON<T: Encodable>(_ payload: T, to url: URL) async throws -> HTTPResponse {
        let body = try JSONEncoder().encode(payload)
        let request = HTTPRequest(
            url: url,
            method: "POST",
            headers: [
                "Content-Type": "application/json",
                "Accept": "application/json",
            ],
            body: body
        )
        return try await httpClient.data(for: request)
    }

    private func decodeXboxTokenResponse(data: Data, stage: String) throws -> XboxTokenResult {
        do {
            let decoded = try JSONDecoder().decode(XboxAuthResponse.self, from: data)
            guard !decoded.token.isEmpty else {
                throw AccountError.invalidResponse(stage: stage, reason: "Missing Xbox Token.")
            }
            guard let claim = decoded.displayClaims.xui.first, !claim.uhs.isEmpty else {
                throw AccountError.invalidResponse(stage: stage, reason: "Missing user hash (uhs).")
            }
            return XboxTokenResult(token: decoded.token, uhs: claim.uhs, xuid: claim.xid)
        } catch let accountError as AccountError {
            throw accountError
        } catch {
            throw AccountError.invalidResponse(stage: stage, reason: error.localizedDescription)
        }
    }

    static func formURLEncodedBody(_ parameters: [(String, String)]) -> Data {
        let encodedPairs = parameters.map { key, value in
            "\(formEncodeComponent(key))=\(formEncodeComponent(value))"
        }
        return Data(encodedPairs.joined(separator: "&").utf8)
    }

    private static func formEncodeComponent(_ component: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return component.addingPercentEncoding(withAllowedCharacters: allowed) ?? component
    }
}

// MARK: - Wire DTOs

private struct MicrosoftTokenResponse: Decodable {
    let accessToken: String
    let refreshToken: String?
    let expiresIn: Int?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
    }
}

private struct MicrosoftErrorResponse: Decodable {
    let error: String?
    let errorDescription: String?

    enum CodingKeys: String, CodingKey {
        case error
        case errorDescription = "error_description"
    }
}

private struct XboxLiveAuthRequest: Encodable {
    let properties: XboxLiveProperties
    let relyingParty: String
    let tokenType: String

    enum CodingKeys: String, CodingKey {
        case properties = "Properties"
        case relyingParty = "RelyingParty"
        case tokenType = "TokenType"
    }
}

private struct XboxLiveProperties: Encodable {
    let authMethod: String
    let siteName: String
    let rpsTicket: String

    enum CodingKeys: String, CodingKey {
        case authMethod = "AuthMethod"
        case siteName = "SiteName"
        case rpsTicket = "RpsTicket"
    }
}

private struct XSTSAuthorizeRequest: Encodable {
    let properties: XSTSProperties
    let relyingParty: String
    let tokenType: String

    enum CodingKeys: String, CodingKey {
        case properties = "Properties"
        case relyingParty = "RelyingParty"
        case tokenType = "TokenType"
    }
}

private struct XSTSProperties: Encodable {
    let sandboxID: String
    let userTokens: [String]

    enum CodingKeys: String, CodingKey {
        case sandboxID = "SandboxId"
        case userTokens = "UserTokens"
    }
}

private struct XboxAuthResponse: Decodable {
    let token: String
    let displayClaims: XboxDisplayClaims

    enum CodingKeys: String, CodingKey {
        case token = "Token"
        case displayClaims = "DisplayClaims"
    }
}

private struct XboxDisplayClaims: Decodable {
    let xui: [XboxXUIClaim]
}

private struct XboxXUIClaim: Decodable {
    let uhs: String
    let xid: String?
}

private struct XboxErrorResponse: Decodable {
    let xErr: UInt64?
    let message: String?

    enum CodingKeys: String, CodingKey {
        case xErr = "XErr"
        case message = "Message"
    }
}

private struct XboxTokenResult {
    let token: String
    let uhs: String
    let xuid: String?
}

private struct MinecraftXboxLoginRequest: Encodable {
    let identityToken: String
}

private struct MinecraftLoginResponse: Decodable {
    let accessToken: String
    let expiresIn: Int

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case expiresIn = "expires_in"
    }
}

private struct MinecraftEntitlementsResponse: Decodable {
    struct Item: Decodable {
        let name: String?
    }

    let items: [Item]
}

private struct MinecraftProfileResponse: Decodable {
    struct Skin: Decodable {
        let state: String?
        let url: String?
    }

    let id: String
    let name: String
    let skins: [Skin]?
}
