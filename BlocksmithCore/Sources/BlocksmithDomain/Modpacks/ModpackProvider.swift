import Foundation

/// Unified domain contract for modpack catalogs and local archive sources.
public protocol ModpackProvider: Sendable {
    var providerType: ModpackProviderType { get }
    var isConfigured: Bool { get }

    func search(query: String) async throws -> [Modpack]
    func getVersions(for modpack: Modpack) async throws -> [ModpackVersion]
    func download(_ version: ModpackVersion) async throws -> URL
}

/// Resolved remote metadata for a CurseForge modpack file reference (`projectID` + `fileID`).
public struct ModpackResolvedFile: Sendable, Equatable {
    public let url: URL?
    public let filename: String
    public let sha1: String?
    public let fileSize: Int?
    public let webURL: URL?

    public init(
        url: URL?,
        filename: String,
        sha1: String? = nil,
        fileSize: Int? = nil,
        webURL: URL? = nil
    ) {
        self.url = url
        self.filename = filename
        self.sha1 = sha1?.lowercased()
        self.fileSize = fileSize
        self.webURL = webURL
    }
}

/// Optional resolver used when importing CurseForge `.zip` manifests whose entries only contain numeric IDs.
public protocol CurseForgeModpackFileResolving: Sendable {
    func resolveFile(projectID: Int, fileID: Int) async throws -> ModpackResolvedFile
}

/// Ordered registry resolving modpack providers cleanly by `ModpackProviderType`.
public struct ModpackProviderRegistry: Sendable {
    private let orderedProviders: [any ModpackProvider]

    public init(providers: [any ModpackProvider]) {
        self.orderedProviders = providers
    }

    public var availableProviders: [ModpackProviderType] {
        orderedProviders.map(\.providerType)
    }

    public func provider(for type: ModpackProviderType) throws -> any ModpackProvider {
        guard let provider = orderedProviders.first(where: { $0.providerType == type }) else {
            throw ModpackError.unsupportedProvider(type)
        }
        return provider
    }

    public func isConfigured(_ type: ModpackProviderType) -> Bool {
        orderedProviders.first(where: { $0.providerType == type })?.isConfigured ?? false
    }
}
