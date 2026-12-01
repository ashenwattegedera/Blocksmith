import Foundation

/// Persistence boundary for non-secret Minecraft account profile metadata (`config/accounts.json`).
public protocol AccountRepository: Sendable {
    func loadStore() async throws -> AccountsStoreDocument
    func saveStore(_ document: AccountsStoreDocument) async throws
}
