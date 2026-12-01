import Foundation
import BlocksmithDomain

/// Application-layer boundary coordinating Microsoft account sign-in, switching,
/// proactive token refresh, sign-out, and active player profile resolution.
public protocol AccountCoordinating: ActiveAccountProviding, Sendable {
    var isOAuthConfigured: Bool { get }

    func listAccounts() async throws -> [MinecraftAccount]
    func activeAccount() async throws -> MinecraftAccount?
    func beginSignIn() async throws -> OAuthAuthorizationRequest
    func completeSignIn(
        callbackURL: URL,
        request: OAuthAuthorizationRequest
    ) async throws -> MinecraftAccount
    func refreshAccount(id: UUID) async throws -> MinecraftAccount
    func setActiveAccount(id: UUID) async throws
    func signOut(id: UUID) async throws
}
