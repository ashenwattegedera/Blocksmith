import Foundation

/// Secure credential store boundary backed by macOS Keychain (`com.blocksmith.launcher.auth`).
public protocol TokenStoring: Sendable {
    func saveTokens(_ tokens: AccountTokenBundle, for accountID: UUID) async throws
    func loadTokens(for accountID: UUID) async throws -> AccountTokenBundle?
    func deleteTokens(for accountID: UUID) async throws
}
