import Foundation

/// Executes the Microsoft OAuth 2.0 + PKCE -> Xbox Live -> XSTS -> Minecraft Services token chain.
public protocol MinecraftAuthService: Sendable {
    var configuration: OAuthConfiguration { get }

    func makeAuthorizationRequest() throws -> OAuthAuthorizationRequest
    func exchangeAuthorizationCode(
        _ code: String,
        codeVerifier: String,
        existingAccountID: UUID?
    ) async throws -> AuthenticatedSession
    func refreshSession(
        refreshToken: String,
        existingAccountID: UUID
    ) async throws -> AuthenticatedSession
}
