import Foundation
import BlocksmithDomain

/// Application-layer boundary coordinating mod/pack search, dependency-resolved installation,
/// toggling, updating, and removal for an instance.
public protocol ModCoordinating: Sendable {
    func isProviderConfigured(_ provider: ModProviderType) -> Bool
    func search(_ query: ModSearchQuery) async throws -> [ModSearchResult]
    func compatibleVersions(
        for project: ModSearchResult,
        instance: MinecraftInstance
    ) async throws -> [ModProjectVersion]
    func listInstalledContent(
        for instance: MinecraftInstance,
        kind: ContentKind
    ) async throws -> [InstalledContentItem]
    func install(
        project: ModSearchResult,
        version: ModProjectVersion?,
        into instance: MinecraftInstance
    ) async throws -> [InstalledContentItem]
    func toggleEnabled(
        _ item: InstalledContentItem,
        enabled: Bool,
        in instance: MinecraftInstance
    ) async throws -> InstalledContentItem
    func remove(
        _ item: InstalledContentItem,
        from instance: MinecraftInstance
    ) async throws
    func checkForUpdates(
        for instance: MinecraftInstance,
        kind: ContentKind
    ) async throws -> [InstalledContentItem]
    func update(
        _ item: InstalledContentItem,
        to version: ModProjectVersion,
        in instance: MinecraftInstance
    ) async throws -> InstalledContentItem
}
