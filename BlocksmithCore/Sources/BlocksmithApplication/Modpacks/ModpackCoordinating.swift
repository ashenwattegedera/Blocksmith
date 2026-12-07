import Foundation
import BlocksmithDomain

/// Application-layer boundary orchestrating modpack discovery, multi-format import,
/// incremental update diffing, and export.
public protocol ModpackCoordinating: Sendable {
    func isProviderConfigured(_ provider: ModpackProviderType) -> Bool
    func search(query: String, provider: ModpackProviderType) async throws -> [Modpack]
    func versions(for modpack: Modpack) async throws -> [ModpackVersion]
    func importModpack(from archiveURL: URL, nameOverride: String?) async throws -> MinecraftInstance
    func importModpack(
        from archiveURL: URL,
        nameOverride: String?,
        progress: (@Sendable (ModpackInstallProgress) -> Void)?
    ) async throws -> MinecraftInstance
    func installModpack(
        _ modpack: Modpack,
        version: ModpackVersion?,
        nameOverride: String?
    ) async throws -> MinecraftInstance
    func installModpack(
        _ modpack: Modpack,
        version: ModpackVersion?,
        nameOverride: String?,
        progress: (@Sendable (ModpackInstallProgress) -> Void)?
    ) async throws -> MinecraftInstance
    func checkForUpdate(for instance: MinecraftInstance) async throws -> ModpackVersion?
    func previewUpdateDiff(
        for instance: MinecraftInstance,
        targetArchiveURL: URL
    ) async throws -> ModpackUpdateDiff
    func updateModpack(
        for instanceID: UUID,
        to version: ModpackVersion
    ) async throws -> MinecraftInstance
    func updateModpack(
        for instanceID: UUID,
        fromArchiveURL: URL
    ) async throws -> MinecraftInstance
    func exportModpack(
        instanceID: UUID,
        to destinationURL: URL,
        format: ModpackExportFormat
    ) async throws -> URL
}

public extension ModpackCoordinating {
    func importModpack(
        from archiveURL: URL,
        nameOverride: String?,
        progress: (@Sendable (ModpackInstallProgress) -> Void)?
    ) async throws -> MinecraftInstance {
        try await importModpack(from: archiveURL, nameOverride: nameOverride)
    }

    func installModpack(
        _ modpack: Modpack,
        version: ModpackVersion?,
        nameOverride: String?,
        progress: (@Sendable (ModpackInstallProgress) -> Void)?
    ) async throws -> MinecraftInstance {
        try await installModpack(modpack, version: version, nameOverride: nameOverride)
    }
}
