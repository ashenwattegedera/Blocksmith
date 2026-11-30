import Foundation
import BlocksmithDomain

/// Coordinates Mojang manifest lookup, recursive `inheritsFrom` traversal, and profile merging.
public final class MinecraftVersionResolutionCoordinator: MinecraftVersionResolving, Sendable {
    private let metadataProvider: MinecraftMetadataProviding
    private let logger: AppLogging

    public init(metadataProvider: MinecraftMetadataProviding, logger: AppLogging) {
        self.metadataProvider = metadataProvider
        self.logger = logger
    }

    public func listAvailableVersions(forceRefresh: Bool = false) async throws -> VersionManifest {
        try await metadataProvider.fetchVersionManifest(forceRefresh: forceRefresh)
    }

    public func resolveVersion(
        id: String,
        in environment: EvaluationEnvironment = .macOSAppleSilicon,
        forceRefresh: Bool = false
    ) async throws -> ResolvedMinecraftVersion {
        let rootMetadata = try await metadataProvider.fetchVersionMetadata(id: id, forceRefresh: forceRefresh)
        return try await resolveProfile(rootMetadata, in: environment, forceRefresh: forceRefresh)
    }

    public func resolveProfile(
        _ childMetadata: MinecraftVersionMetadata,
        in environment: EvaluationEnvironment = .macOSAppleSilicon,
        forceRefresh: Bool = false
    ) async throws -> ResolvedMinecraftVersion {
        var chain: [MinecraftVersionMetadata] = [childMetadata]
        var visitedIDs: Set<String> = [childMetadata.id]
        var current = childMetadata

        while let parentID = current.inheritsFrom {
            if visitedIDs.contains(parentID) {
                throw MinecraftError.cyclicInheritance(chain.map(\.id) + [parentID])
            }

            let parentMetadata: MinecraftVersionMetadata
            do {
                parentMetadata = try await metadataProvider.fetchVersionMetadata(
                    id: parentID,
                    forceRefresh: forceRefresh
                )
            } catch MinecraftError.versionNotFound {
                throw MinecraftError.missingParentVersion(childID: current.id, parentID: parentID)
            }

            visitedIDs.insert(parentID)
            chain.append(parentMetadata)
            current = parentMetadata
        }

        let resolved = try MinecraftVersionMerger.merge(chain: chain, in: environment)
        logger.info(
            "Resolved Minecraft metadata \(resolved.id) (chain: \(resolved.inheritanceChain.joined(separator: " -> ")), libraries: \(resolved.libraries.count))",
            category: .minecraft
        )
        return resolved
    }

    public func fetchAssetIndex(for version: ResolvedMinecraftVersion) async throws -> AssetIndex? {
        guard let reference = version.assetIndex else {
            return nil
        }
        return try await metadataProvider.fetchAssetIndex(for: reference)
    }
}
