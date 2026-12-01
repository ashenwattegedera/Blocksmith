import Foundation

/// Supported account provider types.
public enum AccountType: String, Codable, Sendable, Equatable {
    case microsoft
}

/// Non-secret Minecraft account profile metadata persisted in `config/accounts.json`.
///
/// OAuth refresh tokens and Minecraft access tokens are never stored on this type.
public struct MinecraftAccount: Codable, Identifiable, Sendable, Equatable {
    public let id: UUID
    public let minecraftUUID: String
    public var username: String
    public let accountType: AccountType
    public var xuid: String?
    public var skinURL: URL?
    public var lastAuthenticatedAt: Date
    public var tokenExpiresAt: Date

    public init(
        id: UUID = UUID(),
        minecraftUUID: String,
        username: String,
        accountType: AccountType = .microsoft,
        xuid: String? = nil,
        skinURL: URL? = nil,
        lastAuthenticatedAt: Date = Date(),
        tokenExpiresAt: Date
    ) {
        self.id = id
        self.minecraftUUID = minecraftUUID
        self.username = username
        self.accountType = accountType
        self.xuid = xuid
        self.skinURL = skinURL
        self.lastAuthenticatedAt = lastAuthenticatedAt
        self.tokenExpiresAt = tokenExpiresAt
    }

    /// Returns `true` when the cached Minecraft access token has expired relative to `now`.
    public func isTokenExpired(now: Date = Date()) -> Bool {
        tokenExpiresAt <= now
    }

    /// Returns `true` when the token should be proactively refreshed before launch.
    public func needsRefresh(now: Date = Date(), leeway: TimeInterval = 300) -> Bool {
        tokenExpiresAt.timeIntervalSince(now) <= leeway
    }

    /// Formats a 32-character hexadecimal Mojang UUID as `8-4-4-4-12` when unhyphenated.
    public var formattedMinecraftUUID: String {
        let stripped = minecraftUUID.replacingOccurrences(of: "-", with: "").lowercased()
        guard stripped.count == 32 else {
            return minecraftUUID
        }
        let s0 = stripped.startIndex
        let s1 = stripped.index(s0, offsetBy: 8)
        let s2 = stripped.index(s1, offsetBy: 4)
        let s3 = stripped.index(s2, offsetBy: 4)
        let s4 = stripped.index(s3, offsetBy: 4)
        return "\(stripped[s0..<s1])-\(stripped[s1..<s2])-\(stripped[s2..<s3])-\(stripped[s3..<s4])-\(stripped[s4...])"
    }
}

/// Top-level JSON document persisted at `~/Library/Application Support/Blocksmith/config/accounts.json`.
public struct AccountsStoreDocument: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public var activeAccountID: UUID?
    public var accounts: [MinecraftAccount]

    public init(
        schemaVersion: Int = AccountsStoreDocument.currentSchemaVersion,
        activeAccountID: UUID? = nil,
        accounts: [MinecraftAccount] = []
    ) {
        self.schemaVersion = schemaVersion
        self.activeAccountID = activeAccountID
        self.accounts = accounts
    }

    public static var empty: AccountsStoreDocument {
        AccountsStoreDocument()
    }
}

/// Secret credential payload stored exclusively inside macOS Keychain (`com.blocksmith.launcher.auth`).
public struct AccountTokenBundle: Codable, Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible {
    public let microsoftRefreshToken: String
    public let minecraftAccessToken: String
    public let minecraftTokenExpiresAt: Date
    public let xuid: String

    public init(
        microsoftRefreshToken: String,
        minecraftAccessToken: String,
        minecraftTokenExpiresAt: Date,
        xuid: String = ""
    ) {
        self.microsoftRefreshToken = microsoftRefreshToken
        self.minecraftAccessToken = minecraftAccessToken
        self.minecraftTokenExpiresAt = minecraftTokenExpiresAt
        self.xuid = xuid
    }

    public var description: String {
        "AccountTokenBundle(<redacted>)"
    }

    public var debugDescription: String {
        "AccountTokenBundle(<redacted>)"
    }
}
