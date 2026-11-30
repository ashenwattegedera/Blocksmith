import Foundation

/// Domain errors raised while validating, loading, creating, or deleting instances.
public enum InstanceError: Error, Sendable, Equatable, LocalizedError {
    /// No instance exists with the requested identifier.
    case notFound(UUID)

    /// The instance name is empty or whitespace-only.
    case emptyName

    /// The target Minecraft game version string is empty or whitespace-only.
    case emptyGameVersion

    /// Another instance already uses the provided name.
    case duplicateName(String)

    /// The memory allocation range is invalid (must be at least 128 MB and min <= max).
    case invalidMemoryRange(minimumMB: Int, maximumMB: Int)

    /// The relative game directory path escapes the instance folder or is malformed.
    case invalidRelativeGameDirectory(String)

    /// The instance cannot be deleted or modified destructively while running.
    case instanceCurrentlyRunning(UUID)

    /// The archive file could not be read or does not match the Blocksmith archive format.
    case invalidArchive(path: String, reason: String)

    /// The archive contains an unsafe path (traversal, absolute path, backslash, or symlink).
    case unsafeArchiveEntry(path: String)

    /// Creating or extracting the instance archive failed.
    case archiveOperationFailed(path: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case .notFound(let id):
            "Instance \(id.uuidString) could not be found."
        case .emptyName:
            "Instance name cannot be empty."
        case .emptyGameVersion:
            "Minecraft version cannot be empty."
        case .duplicateName(let name):
            "An instance named \"\(name)\" already exists."
        case .invalidMemoryRange(let minimumMB, let maximumMB):
            "Invalid memory allocation (\(minimumMB) MB – \(maximumMB) MB). Minimum must be at least 128 MB and not exceed maximum."
        case .invalidRelativeGameDirectory(let path):
            "Invalid relative game directory \"\(path)\". Must be a safe relative path inside the instance folder."
        case .instanceCurrentlyRunning(let id):
            "Instance \(id.uuidString) is currently running. Stop Minecraft before modifying or deleting it."
        case .invalidArchive(let path, let reason):
            "Invalid instance archive at \"\(path)\": \(reason)"
        case .unsafeArchiveEntry(let path):
            "Blocked unsafe archive entry \"\(path)\" due to path traversal or symlink security check."
        case .archiveOperationFailed(let path, let reason):
            "Archive operation failed at \"\(path)\": \(reason)"
        }
    }
}
