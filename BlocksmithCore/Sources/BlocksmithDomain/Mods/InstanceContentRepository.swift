import Foundation

/// Persistence and filesystem boundary for per-instance mods, resource packs, and shader packs.
public protocol InstanceContentRepository: Sendable {
    nonisolated func contentDirectoryURL(for instance: MinecraftInstance, kind: ContentKind) -> URL
    func listInstalledContent(for instance: MinecraftInstance, kind: ContentKind) async throws -> [InstalledContentItem]
    func setEnabled(_ enabled: Bool, filename: String, kind: ContentKind, for instance: MinecraftInstance) async throws -> InstalledContentItem
    func removeContent(filename: String, kind: ContentKind, for instance: MinecraftInstance) async throws
    func loadManifest(for instanceID: UUID) async throws -> InstalledContentManifest
    func saveManifest(_ manifest: InstalledContentManifest, for instanceID: UUID) async throws
}
