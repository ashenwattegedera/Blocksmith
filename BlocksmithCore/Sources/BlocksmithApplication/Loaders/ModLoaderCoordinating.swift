import Foundation
import BlocksmithDomain

/// Application-layer boundary exposing supported mod loaders and available loader versions.
public protocol ModLoaderCoordinating: Sendable {
    var supportedLoaders: [LoaderConfiguration.LoaderType] { get }

    func availableVersions(
        for loaderType: LoaderConfiguration.LoaderType,
        minecraftVersion: String,
        forceRefresh: Bool
    ) async throws -> [LoaderVersion]
}
