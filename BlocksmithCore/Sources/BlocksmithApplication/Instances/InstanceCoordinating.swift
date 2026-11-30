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

    /// Deletes an instance and its local directory.
    func deleteInstance(id: UUID) async throws

    /// Resolves the working game directory URL for a given instance.
    func gameDirectoryURL(for instance: MinecraftInstance) -> URL
}
