import Foundation
import BlocksmithDomain

/// Application-layer boundary for managing Minecraft instances.
public protocol InstanceCoordinating: Sendable {
    /// Lists all instances sorted by most recently played, then creation date, then name.
    func listInstances() async throws -> [MinecraftInstance]

    /// Loads a specific instance by identifier.
    func loadInstance(id: UUID) async throws -> MinecraftInstance

    /// Validates, creates, and persists a new instance.
    func createInstance(_ request: CreateInstanceRequest) async throws -> MinecraftInstance

    /// Validates and updates an existing instance.
    func updateInstance(_ instance: MinecraftInstance) async throws -> MinecraftInstance

    /// Clones an existing instance and its isolated game files under a new UUID.
    func cloneInstance(id: UUID, newName: String?) async throws -> MinecraftInstance

    /// Exports an instance and selected game directories into a `.blocksmith.zip` archive.
    func exportInstance(
        id: UUID,
        to destinationURL: URL,
        options: InstanceExportOptions
    ) async throws -> URL

    /// Safely validates and imports an instance archive into storage.
    func importInstance(from archiveURL: URL, nameOverride: String?) async throws -> MinecraftInstance

    /// Lists available Minecraft versions from metadata/cache for the New Instance wizard.
    func availableMinecraftVersions(forceRefresh: Bool) async throws -> [VersionManifest.Summary]

    /// Deletes an instance and its local directory.
    func deleteInstance(id: UUID) async throws

    /// Resolves the working game directory URL for a given instance.
    func gameDirectoryURL(for instance: MinecraftInstance) -> URL
}

public extension InstanceCoordinating {
    func cloneInstance(id: UUID) async throws -> MinecraftInstance {
        try await cloneInstance(id: id, newName: nil)
    }

    func exportInstance(id: UUID, to destinationURL: URL) async throws -> URL {
        try await exportInstance(id: id, to: destinationURL, options: InstanceExportOptions())
    }

    func importInstance(from archiveURL: URL) async throws -> MinecraftInstance {
        try await importInstance(from: archiveURL, nameOverride: nil)
    }

    func availableMinecraftVersions() async throws -> [VersionManifest.Summary] {
        try await availableMinecraftVersions(forceRefresh: false)
    }
}
