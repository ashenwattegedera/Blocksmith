import Foundation

/// Adapter contract for querying mod loader versions and preparing/finalizing loader installations.
public protocol ModLoaderInstalling: Sendable {
    var loaderType: LoaderConfiguration.LoaderType { get }

    func availableVersions(
        for minecraftVersion: String,
        forceRefresh: Bool
    ) async throws -> [LoaderVersion]

    func prepareInstallation(
        for minecraftVersion: String,
        loaderVersion: String,
        stagingDirectoryURL: URL,
        forceRefresh: Bool
    ) async throws -> LoaderPreparedInstallation

    func finalizeInstallation(
        _ prepared: LoaderPreparedInstallation,
        clientJARURL: URL,
        librariesRootURL: URL,
        stagingDirectoryURL: URL
    ) async throws
}

public extension ModLoaderInstalling {
    func finalizeInstallation(
        _ prepared: LoaderPreparedInstallation,
        clientJARURL: URL,
        librariesRootURL: URL,
        stagingDirectoryURL: URL
    ) async throws {}
}
