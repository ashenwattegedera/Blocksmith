import Foundation
import BlocksmithDomain

/// Persists non-secret account profile metadata atomically at `~/Library/Application Support/Blocksmith/config/accounts.json`.
public actor FileAccountRepository: AccountRepository {
    private let paths: StoragePaths
    private let fileManager: FileManager
    private let jsonStore = AtomicJSONFileStore()

    public init(paths: StoragePaths, fileManager: FileManager = .default) {
        self.paths = paths
        self.fileManager = fileManager
    }

    public func loadStore() async throws -> AccountsStoreDocument {
        let fileURL = paths.accountsFileURL
        guard fileManager.fileExists(atPath: fileURL.path) else {
            return .empty
        }
        return try jsonStore.read(
            AccountsStoreDocument.self,
            from: fileURL,
            maxSchemaVersion: AccountsStoreDocument.currentSchemaVersion
        )
    }

    public func saveStore(_ document: AccountsStoreDocument) async throws {
        let fileURL = paths.accountsFileURL
        if fileManager.fileExists(atPath: fileURL.path) {
            _ = try jsonStore.read(
                AccountsStoreDocument.self,
                from: fileURL,
                maxSchemaVersion: AccountsStoreDocument.currentSchemaVersion
            )
        }
        try jsonStore.write(document, to: fileURL, fileManager: fileManager)
    }
}
