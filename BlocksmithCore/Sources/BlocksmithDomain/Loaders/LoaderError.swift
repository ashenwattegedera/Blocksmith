import Foundation

/// Domain errors raised while resolving, preparing, or executing mod loader installations.
public enum LoaderError: Error, Sendable, Equatable, LocalizedError {
    case unsupportedLoader(LoaderConfiguration.LoaderType)
    case unsupportedGameVersion(loader: LoaderConfiguration.LoaderType, gameVersion: String)
    case loaderVersionNotFound(loader: LoaderConfiguration.LoaderType, version: String, gameVersion: String)
    case missingLoaderVersion(LoaderConfiguration.LoaderType)
    case invalidMetadata(loader: LoaderConfiguration.LoaderType, reason: String)
    case httpFailure(loader: LoaderConfiguration.LoaderType, statusCode: Int)
    case installerExecutionFailed(loader: LoaderConfiguration.LoaderType, reason: String)
    /// A downloaded installer or a processor output did not match its published checksum.
    case integrityCheckFailed(loader: LoaderConfiguration.LoaderType, artifact: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedLoader(let type):
            return "No mod loader adapter is registered for \(type.displayName)."
        case let .unsupportedGameVersion(loader, gameVersion):
            return "\(loader.displayName) does not support Minecraft \(gameVersion)."
        case let .loaderVersionNotFound(loader, version, gameVersion):
            return "\(loader.displayName) version \(version) is unavailable for Minecraft \(gameVersion)."
        case .missingLoaderVersion(let loader):
            return "A \(loader.displayName) version must be selected before installing."
        case let .invalidMetadata(loader, reason):
            return "Received invalid \(loader.displayName) metadata: \(reason)"
        case let .httpFailure(loader, statusCode):
            return "\(loader.displayName) metadata server returned HTTP status \(statusCode)."
        case let .installerExecutionFailed(loader, reason):
            return "\(loader.displayName) installer execution failed: \(reason)"
        case let .integrityCheckFailed(loader, artifact, reason):
            return "\(loader.displayName) integrity check failed for \(artifact): \(reason)"
        }
    }
}
