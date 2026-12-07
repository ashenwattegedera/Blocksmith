import Foundation

/// Domain errors raised during Mojang metadata retrieval, parsing, and version resolution.
public enum MinecraftError: Error, Sendable, Equatable, LocalizedError {
    /// Requested Minecraft version ID does not exist in the manifest.
    case versionNotFound(String)

    /// Version or asset metadata JSON is malformed or missing required fields.
    case invalidMetadata(versionID: String, reason: String)

    /// `inheritsFrom` chain contains a cycle.
    case cyclicInheritance([String])

    /// An inherited parent version could not be found.
    case missingParentVersion(childID: String, parentID: String)

    /// A library Maven coordinate string is invalid or unsafe.
    case invalidMavenCoordinate(String)

    /// Metadata referenced a file path or identifier that could escape the shared cache directories.
    case unsafeArtifactPath(String)

    /// Resolved version inheritance chain did not specify a `mainClass`.
    case missingMainClass(versionID: String)

    /// SHA-1 verification failed for downloaded or cached metadata.
    case checksumMismatch(expected: String, actual: String)

    /// Network transport failed before receiving an HTTP response.
    case networkError(url: String, reason: String)

    /// Server returned a non-2xx HTTP status code.
    case httpStatusError(url: String, statusCode: Int)

    public var errorDescription: String? {
        switch self {
        case .versionNotFound(let id):
            "Minecraft version \"\(id)\" was not found in Mojang's version manifest."
        case .invalidMetadata(let versionID, let reason):
            "Invalid metadata for version \"\(versionID)\": \(reason)"
        case .cyclicInheritance(let chain):
            "Cyclic version inheritance detected: \(chain.joined(separator: " -> "))."
        case .missingParentVersion(let childID, let parentID):
            "Version \"\(childID)\" inherits from missing parent version \"\(parentID)\"."
        case .invalidMavenCoordinate(let coordinate):
            "Invalid Maven coordinate: \"\(coordinate)\"."
        case .unsafeArtifactPath(let path):
            "Metadata references an unsafe file path or identifier: \"\(path)\"."
        case .missingMainClass(let versionID):
            "Resolved metadata for \"\(versionID)\" is missing a mainClass."
        case .checksumMismatch(let expected, let actual):
            "SHA-1 checksum mismatch (expected \(expected), got \(actual))."
        case .networkError(let url, let reason):
            "Network request failed for \(url): \(reason)"
        case .httpStatusError(let url, let statusCode):
            "HTTP \(statusCode) returned from \(url)."
        }
    }
}
