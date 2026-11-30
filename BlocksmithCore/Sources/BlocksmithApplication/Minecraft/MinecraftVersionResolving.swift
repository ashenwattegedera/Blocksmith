import Foundation
import BlocksmithDomain

/// Application-layer boundary for browsing Mojang versions and resolving inheritance chains.
public protocol MinecraftVersionResolving: Sendable {
    /// Returns the Mojang `version_manifest_v2.json` index.
    func listAvailableVersions(forceRefresh: Bool) async throws -> VersionManifest

    /// Fetches and resolves a Minecraft version (walking any `inheritsFrom` parent chain).
    func resolveVersion(
        id: String,
        in environment: EvaluationEnvironment,
        forceRefresh: Bool
    ) async throws -> ResolvedMinecraftVersion

    /// Resolves a pre-loaded child metadata profile (such as Fabric) against its parent chain.
    func resolveProfile(
        _ childMetadata: MinecraftVersionMetadata,
        in environment: EvaluationEnvironment,
        forceRefresh: Bool
    ) async throws -> ResolvedMinecraftVersion

    /// Fetches the asset index referenced by a resolved version, if present.
    func fetchAssetIndex(for version: ResolvedMinecraftVersion) async throws -> AssetIndex?
}
