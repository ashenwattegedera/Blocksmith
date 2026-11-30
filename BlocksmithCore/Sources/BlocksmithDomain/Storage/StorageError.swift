import Foundation

/// Errors raised during configuration, metadata, or filesystem persistence operations.
public enum StorageError: Error, Sendable, Equatable, LocalizedError {
    /// A persisted JSON file declares a newer schema version than this build supports.
    case unsupportedSchemaVersion(found: Int, supported: Int)

    /// A persisted JSON file could not be decoded.
    case corruptJSON(path: String, reason: String)

    /// An underlying filesystem read, write, or replacement operation failed.
    case ioFailure(path: String, reason: String)

    /// Provided launcher settings failed validation.
    case invalidSettings(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedSchemaVersion(let found, let supported):
            "Configuration schema version \(found) is newer than supported version \(supported). Please update Blocksmith."
        case .corruptJSON(let path, let reason):
            "Failed to parse configuration at \(path): \(reason)"
        case .ioFailure(let path, let reason):
            "Storage operation failed at \(path): \(reason)"
        case .invalidSettings(let reason):
            reason
        }
    }
}
