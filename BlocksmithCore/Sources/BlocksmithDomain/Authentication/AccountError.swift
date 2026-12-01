import Foundation

/// Well-known Xbox Live / XSTS `XErr` status codes returned during authentication.
public enum XboxAuthErrorCode: Sendable {
    public static let noXboxProfile: UInt64 = 2_148_916_233
    public static let regionUnavailable: UInt64 = 2_148_916_235
    public static let adultVerificationRequiredSouthKorea1: UInt64 = 2_148_916_236
    public static let adultVerificationRequiredSouthKorea2: UInt64 = 2_148_916_237
    public static let underageAccount: UInt64 = 2_148_916_238

    /// Maps a numeric Xbox `XErr` value to a user-facing diagnostic message.
    public static func userMessage(for code: UInt64, fallback: String?) -> String {
        switch code {
        case noXboxProfile:
            return "This Microsoft account does not have an Xbox profile yet. Sign in at xbox.com once to create an Xbox Live profile, then try again."
        case regionUnavailable:
            return "Xbox Live is not available in your Microsoft account's region."
        case adultVerificationRequiredSouthKorea1, adultVerificationRequiredSouthKorea2:
            return "Xbox Live requires adult verification for this account in your region."
        case underageAccount:
            return "This Microsoft account is a child/underage account and must be added to a Microsoft Family group by an adult before signing in."
        default:
            if let fallback, !fallback.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "\(fallback) (Xbox error \(code))."
            }
            return "Xbox Live authentication failed with error code \(code)."
        }
    }
}

/// Errors raised across Microsoft OAuth, Xbox Live, Minecraft Services, and Keychain credential operations.
public enum AccountError: Error, Sendable, Equatable, LocalizedError {
    case oauthNotConfigured
    case userCancelled
    case oauthError(code: String, description: String?)
    case stateMismatch
    case missingAuthorizationCode
    case httpFailure(stage: String, statusCode: Int)
    case invalidResponse(stage: String, reason: String)
    case xboxAuthFailed(code: UInt64, message: String)
    case minecraftNotOwned
    case accountNotFound(UUID)
    case credentialsMissing(UUID)
    case tokenRefreshRequired(UUID)
    case keychainError(status: Int32, operation: String)

    public var errorDescription: String? {
        switch self {
        case .oauthNotConfigured:
            return "Microsoft OAuth client ID is not configured. Set BLOCKSMITH_MICROSOFT_CLIENT_ID in the environment or BlocksmithMicrosoftClientID in Info.plist."
        case .userCancelled:
            return "Microsoft sign-in was cancelled."
        case let .oauthError(code, description):
            if let description, !description.isEmpty {
                return "Microsoft OAuth returned \(code): \(description)"
            }
            return "Microsoft OAuth returned an error: \(code)."
        case .stateMismatch:
            return "OAuth state validation failed. Please try signing in again."
        case .missingAuthorizationCode:
            return "Microsoft OAuth callback did not include an authorization code."
        case let .httpFailure(stage, statusCode):
            return "\(stage) failed with HTTP status \(statusCode)."
        case let .invalidResponse(stage, reason):
            return "Received an invalid response during \(stage): \(reason)"
        case let .xboxAuthFailed(_, message):
            return message
        case .minecraftNotOwned:
            return "This Microsoft account does not own Minecraft: Java Edition."
        case let .accountNotFound(id):
            return "No signed-in account was found with ID \(id.uuidString)."
        case let .credentialsMissing(id):
            return "Saved credentials are missing from macOS Keychain for account \(id.uuidString). Please sign in again."
        case let .tokenRefreshRequired(id):
            return "Authentication session expired or missing credentials for account \(id.uuidString). Please re-authenticate."
        case let .keychainError(status, operation):
            return "macOS Keychain \(operation) failed with status \(status)."
        }
    }
}
