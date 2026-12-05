import Foundation

/// API client contract for searching and resolving compatible versions from a mod/pack platform.
public protocol ModProviding: Sendable {
    var providerType: ModProviderType { get }
    var isConfigured: Bool { get }

    func search(_ query: ModSearchQuery) async throws -> [ModSearchResult]
    func compatibleVersions(
        projectID: String,
        kind: ContentKind,
        gameVersion: String,
        loader: LoaderConfiguration.LoaderType?
    ) async throws -> [ModProjectVersion]
    func version(id: String, projectID: String?) async throws -> ModProjectVersion
}
