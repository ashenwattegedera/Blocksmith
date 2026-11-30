import Foundation

/// Persistence abstraction for storing and retrieving `MinecraftInstance` metadata.
public protocol InstanceRepository: Sendable {
    /// Returns all persisted instances.
    func listInstances() async throws -> [MinecraftInstance]

    /// Loads a single instance by identifier.
    func loadInstance(id: UUID) async throws -> MinecraftInstance

    /// Persists a validated instance configuration and ensures its directory structure exists.
    func saveInstance(_ instance: MinecraftInstance) async throws

    /// Atomically clones an existing instance's isolated game directory and resolved metadata to `clonedInstance`.
    func cloneInstance(sourceID: UUID, clonedInstance: MinecraftInstance) async throws

    /// Removes the instance directory and configuration for the given identifier.
    func deleteInstance(id: UUID) async throws

    /// Resolves the concrete working game directory URL for an instance.
    func gameDirectoryURL(for instance: MinecraftInstance) -> URL
}
