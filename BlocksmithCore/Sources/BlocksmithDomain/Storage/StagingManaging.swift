import Foundation

/// Resolves shared cache and instance-scoped artifact destinations without exposing `FileManager` to application layers.
public protocol ArtifactPathResolving: Sendable {
    func clientJARURL(versionID: String) -> URL
    func libraryURL(relativePath: String) -> URL
    func assetObjectURL(relativeObjectPath: String) -> URL
    func instanceResolvedProfileURL(instanceID: UUID) -> URL
    func librariesDirectoryURL() -> URL
}

public extension ArtifactPathResolving {
    func librariesDirectoryURL() -> URL {
        libraryURL(relativePath: "__placeholder__").deletingLastPathComponent()
    }
}

/// Manages temporary staging directories and atomic installation metadata commits.
public protocol StagingManaging: Sendable {
    /// Allocates `staging/<operationID>/` for an in-progress installation.
    func createStagingDirectory(operationID: UUID) async throws -> URL

    /// Removes `staging/<operationID>/` during cleanup or cancellation.
    func cleanupStagingDirectory(operationID: UUID) async

    /// Removes abandoned `staging/*` artifacts left behind by prior interrupted runs.
    @discardableResult
    func cleanupOrphanedStagingDirectories() async -> Int

    /// Stages and atomically commits `resolved_version.json` for `instanceID`.
    func commitResolvedProfile(
        _ snapshot: ResolvedMinecraftVersionSnapshot,
        for instanceID: UUID,
        operationID: UUID
    ) async throws

    /// Stages and atomically commits the child mod loader `MinecraftVersionMetadata` profile (`loader_profile.json`).
    func commitLoaderProfile(
        _ profile: MinecraftVersionMetadata,
        for instanceID: UUID,
        operationID: UUID
    ) async throws
}

public extension StagingManaging {
    func commitLoaderProfile(
        _ profile: MinecraftVersionMetadata,
        for instanceID: UUID,
        operationID: UUID
    ) async throws {}
}
