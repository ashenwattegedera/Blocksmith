import Foundation
import Security
import BlocksmithDomain

/// Stores secret Microsoft/Minecraft OAuth credentials exclusively inside macOS Keychain.
public actor KeychainTokenStore: TokenStoring {
    public static let defaultServiceName = "com.blocksmith.launcher.auth"

    private let serviceName: String

    public init(serviceName: String = KeychainTokenStore.defaultServiceName) {
        self.serviceName = serviceName
    }

    public func saveTokens(_ tokens: AccountTokenBundle, for accountID: UUID) async throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data: Data
        do {
            data = try encoder.encode(tokens)
        } catch {
            throw AccountError.invalidResponse(stage: "Keychain encoding", reason: error.localizedDescription)
        }

        let accountKey = Self.accountKey(for: accountID)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: accountKey,
        ]
        let attributesToUpdate: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributesToUpdate as CFDictionary)
        switch updateStatus {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            var addQuery = query
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            addQuery[kSecAttrLabel as String] = "Blocksmith Minecraft Account"
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw AccountError.keychainError(status: addStatus, operation: "save")
            }
        default:
            throw AccountError.keychainError(status: updateStatus, operation: "update")
        }
    }

    public func loadTokens(for accountID: UUID) async throws -> AccountTokenBundle? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: Self.accountKey(for: accountID),
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw AccountError.keychainError(status: status, operation: "load")
        }
        guard let data = result as? Data else {
            throw AccountError.invalidResponse(stage: "Keychain read", reason: "Keychain item payload was not binary data.")
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(AccountTokenBundle.self, from: data)
        } catch {
            throw AccountError.invalidResponse(stage: "Keychain decode", reason: error.localizedDescription)
        }
    }

    public func deleteTokens(for accountID: UUID) async throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: Self.accountKey(for: accountID),
        ]

        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw AccountError.keychainError(status: status, operation: "delete")
        }
    }

    static func accountKey(for accountID: UUID) -> String {
        "account.\(accountID.uuidString).tokens"
    }
}
