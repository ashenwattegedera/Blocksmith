import Foundation
import BlocksmithDomain

/// Coordinates mod loader version queries across registered `ModLoaderInstalling` adapters.
public final class ModLoaderCoordinator: ModLoaderCoordinating, Sendable {
    private let registry: ModLoaderRegistry
    private let logger: AppLogging

    public init(registry: ModLoaderRegistry, logger: AppLogging) {
        self.registry = registry
        self.logger = logger
    }

    public var supportedLoaders: [LoaderConfiguration.LoaderType] {
        registry.supportedLoaders
    }

    public func availableVersions(
        for loaderType: LoaderConfiguration.LoaderType,
        minecraftVersion: String,
        forceRefresh: Bool = false
    ) async throws -> [LoaderVersion] {
        let trimmedGameVersion = minecraftVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedGameVersion.isEmpty else {
            return []
        }

        let installer = try registry.installer(for: loaderType)
        logger.debug("Querying \(loaderType.displayName) versions for Minecraft \(trimmedGameVersion)", category: .loaders)
        return try await installer.availableVersions(for: trimmedGameVersion, forceRefresh: forceRefresh)
    }
}
