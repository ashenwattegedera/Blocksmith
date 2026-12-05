import Foundation

/// Domain errors raised during mod/pack discovery, dependency resolution, verification, and management.
public enum ModError: Error, Sendable, Equatable, LocalizedError {
    case unsupportedProvider(ModProviderType)
    case curseForgeAPIKeyMissing
    case externalDownloadRequired(projectName: String, url: URL?)
    case noCompatibleVersion(projectName: String, gameVersion: String, loader: String?)
    case dependencyResolutionFailed(projectID: String, reason: String)
    case cyclicDependency([String])
    case invalidFilename(String)
    case httpFailure(provider: ModProviderType, statusCode: Int)
    case invalidMetadata(provider: ModProviderType, reason: String)
    case itemNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedProvider(let provider):
            return "\(provider.displayName) provider is not registered."
        case .curseForgeAPIKeyMissing:
            return "CurseForge API key is not configured. Set BLOCKSMITH_CURSEFORGE_API_KEY in the environment or BlocksmithCurseForgeAPIKey in Info.plist."
        case let .externalDownloadRequired(projectName, url):
            if let url {
                return "\"\(projectName)\" restricts third-party launcher downloads. Download it manually from \(url.absoluteString) and place it in your instance folder."
            }
            return "\"\(projectName)\" restricts third-party launcher downloads and must be downloaded manually."
        case let .noCompatibleVersion(projectName, gameVersion, loader):
            if let loader {
                return "No compatible version of \"\(projectName)\" found for Minecraft \(gameVersion) (\(loader))."
            }
            return "No compatible version of \"\(projectName)\" found for Minecraft \(gameVersion)."
        case let .dependencyResolutionFailed(projectID, reason):
            return "Failed to resolve required dependency \"\(projectID)\": \(reason)"
        case .cyclicDependency(let chain):
            return "Detected cyclic mod dependency chain: \(chain.joined(separator: " -> "))."
        case .invalidFilename(let filename):
            return "Unsafe or invalid content filename: \"\(filename)\"."
        case let .httpFailure(provider, statusCode):
            return "\(provider.displayName) API returned HTTP status \(statusCode)."
        case let .invalidMetadata(provider, reason):
            return "Received invalid metadata from \(provider.displayName): \(reason)"
        case .itemNotFound(let name):
            return "Content item \"\(name)\" was not found."
        }
    }
}
