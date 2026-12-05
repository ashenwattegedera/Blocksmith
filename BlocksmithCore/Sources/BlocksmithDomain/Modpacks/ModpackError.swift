import Foundation

/// Domain errors raised during modpack search, archive parsing, security validation, import, update, and export.
public enum ModpackError: Error, Sendable, Equatable, LocalizedError {
    case unsupportedProvider(ModpackProviderType)
    case unsupportedFormat(path: String, reason: String)
    case unsafeArchiveEntry(path: String)
    case invalidManifest(format: ModpackFormat, reason: String)
    case missingRequiredMetadata(field: String)
    case curseForgeAPIKeyMissing
    case externalDownloadRequired(projectName: String, url: URL?)
    case noCompatibleVersion(packName: String)
    case httpFailure(provider: ModpackProviderType, statusCode: Int)
    case archiveOperationFailed(path: String, reason: String)
    case notAModpackInstance(UUID)
    case updateSourceUnavailable(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedProvider(let provider):
            return "\(provider.displayName) modpack provider is not registered."
        case let .unsupportedFormat(path, reason):
            let name = URL(fileURLWithPath: path).lastPathComponent
            return "Unsupported modpack archive \"\(name)\": \(reason)"
        case .unsafeArchiveEntry(let path):
            return "Modpack archive contains an unsafe or disallowed entry path: \"\(path)\"."
        case let .invalidManifest(format, reason):
            return "Invalid \(format.displayName) manifest: \(reason)"
        case .missingRequiredMetadata(let field):
            return "Modpack manifest is missing required metadata field: \(field)."
        case .curseForgeAPIKeyMissing:
            return "CurseForge API key is not configured. Set BLOCKSMITH_CURSEFORGE_API_KEY in the environment or BlocksmithCurseForgeAPIKey in Info.plist."
        case let .externalDownloadRequired(projectName, url):
            if let url {
                return "\"\(projectName)\" restricts third-party launcher downloads. Download it manually from \(url.absoluteString) to complete installation."
            }
            return "\"\(projectName)\" restricts third-party launcher downloads and must be downloaded manually."
        case .noCompatibleVersion(let packName):
            return "No downloadable modpack version was found for \"\(packName)\"."
        case let .httpFailure(provider, statusCode):
            return "\(provider.displayName) modpack API returned HTTP status \(statusCode)."
        case let .archiveOperationFailed(path, reason):
            let name = URL(fileURLWithPath: path).lastPathComponent
            return "Modpack archive operation failed for \"\(name)\": \(reason)"
        case .notAModpackInstance(let id):
            return "Instance \(id.uuidString) is not tracked as a modpack."
        case .updateSourceUnavailable(let name):
            return "No upstream update source is linked for modpack \"\(name)\". Update by importing a newer archive."
        }
    }
}
