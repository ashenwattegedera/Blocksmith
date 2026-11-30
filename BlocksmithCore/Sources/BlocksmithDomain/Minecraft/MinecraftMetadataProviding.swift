import Foundation

/// Infrastructure abstraction for retrieving and caching Mojang metadata.
public protocol MinecraftMetadataProviding: Sendable {
    /// Fetches (or reads cached) `version_manifest_v2.json`.
    func fetchVersionManifest(forceRefresh: Bool) async throws -> VersionManifest

    /// Fetches (or reads SHA-1 verified cached) version metadata for `id`.
    func fetchVersionMetadata(id: String, forceRefresh: Bool) async throws -> MinecraftVersionMetadata

    /// Fetches (or reads SHA-1 verified cached) asset index JSON for `reference`.
    func fetchAssetIndex(for reference: AssetIndexReference) async throws -> AssetIndex
}
