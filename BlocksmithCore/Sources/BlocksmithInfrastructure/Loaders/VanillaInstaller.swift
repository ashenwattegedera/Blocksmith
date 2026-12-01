import Foundation
import BlocksmithDomain

/// Baseline `ModLoaderInstalling` adapter representing unmodded Vanilla Minecraft.
public struct VanillaInstaller: ModLoaderInstalling {
    public let loaderType: LoaderConfiguration.LoaderType = .vanilla

    public init() {}

    public func availableVersions(
        for minecraftVersion: String,
        forceRefresh: Bool
    ) async throws -> [LoaderVersion] {
        []
    }

    public func prepareInstallation(
        for minecraftVersion: String,
        loaderVersion: String,
        stagingDirectoryURL: URL,
        forceRefresh: Bool
    ) async throws -> LoaderPreparedInstallation {
        .vanilla
    }
}
