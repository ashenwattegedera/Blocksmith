import Foundation
import BlocksmithDomain

/// Configuration for the CurseForge Core v1 API.
public struct CurseForgeConfiguration: Sendable, Equatable {
    public static let defaultBaseURL = URL(string: "https://api.curseforge.com/v1")!
    public static let minecraftGameID = 432

    public let apiKey: String
    public let baseURL: URL

    public init(apiKey: String, baseURL: URL = CurseForgeConfiguration.defaultBaseURL) {
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.baseURL = baseURL
    }

    public var isConfigured: Bool {
        !apiKey.isEmpty
    }

    public static func fromEnvironment(
        _ environment: [String: String] = ProcessInfo.processInfo.environment,
        bundleInfo: [String: Any]? = Bundle.main.infoDictionary
    ) -> CurseForgeConfiguration {
        let envKey = environment["BLOCKSMITH_CURSEFORGE_API_KEY"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let plistKey = (bundleInfo?["BlocksmithCurseForgeAPIKey"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedKey = (envKey?.isEmpty == false) ? envKey! : (plistKey ?? "")
        return CurseForgeConfiguration(apiKey: resolvedKey)
    }
}

/// `ModProviding` client integrating the CurseForge Core v1 API.
public final class CurseForgeAPIClient: ModProviding, Sendable {
    public let providerType: ModProviderType = .curseforge
    public var isConfigured: Bool { configuration.isConfigured }

    private let httpClient: HTTPClient
    private let configuration: CurseForgeConfiguration
    private let logger: AppLogging

    public init(
        httpClient: HTTPClient,
        configuration: CurseForgeConfiguration,
        logger: AppLogging
    ) {
        self.httpClient = httpClient
        self.configuration = configuration
        self.logger = logger
    }

    public func search(_ query: ModSearchQuery) async throws -> [ModSearchResult] {
        guard configuration.isConfigured else {
            throw ModError.curseForgeAPIKeyMissing
        }

        let searchURL = configuration.baseURL
            .appendingPathComponent("mods", isDirectory: true)
            .appendingPathComponent("search", isDirectory: false)
        guard var components = URLComponents(url: searchURL, resolvingAgainstBaseURL: false) else {
            throw ModError.invalidMetadata(provider: .curseforge, reason: "Invalid CurseForge search URL.")
        }

        var items: [URLQueryItem] = [
            URLQueryItem(name: "gameId", value: String(CurseForgeConfiguration.minecraftGameID)),
            URLQueryItem(name: "classId", value: String(Self.classID(for: query.kind))),
            URLQueryItem(name: "pageSize", value: String(max(1, min(50, query.limit)))),
            URLQueryItem(name: "index", value: String(max(0, query.offset))),
        ]
        let trimmedQuery = query.query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedQuery.isEmpty {
            items.append(URLQueryItem(name: "searchFilter", value: trimmedQuery))
        }
        let trimmedGameVersion = query.gameVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedGameVersion.isEmpty {
            items.append(URLQueryItem(name: "gameVersion", value: trimmedGameVersion))
        }
        if query.kind == .mod, let loaderType = Self.curseForgeLoaderType(for: query.loader) {
            items.append(URLQueryItem(name: "modLoaderType", value: String(loaderType)))
        }
        components.queryItems = items

        guard let url = components.url else {
            throw ModError.invalidMetadata(provider: .curseforge, reason: "Unable to encode CurseForge search URL.")
        }

        logger.debug("Searching CurseForge (\(query.kind.rawValue)) for \"\(trimmedQuery)\"", category: .mods)
        let response = try await performGET(url: url)
        let decoded: CurseForgeSearchResponse
        do {
            decoded = try JSONDecoder().decode(CurseForgeSearchResponse.self, from: response.data)
        } catch {
            throw ModError.invalidMetadata(provider: .curseforge, reason: error.localizedDescription)
        }

        return decoded.data.map { mod in
            ModSearchResult(
                provider: .curseforge,
                projectID: String(mod.id),
                slug: mod.slug,
                title: mod.name,
                summary: mod.summary ?? "",
                author: mod.authors?.first?.name ?? "Unknown",
                kind: query.kind,
                downloadCount: mod.downloadCount ?? 0,
                iconURL: mod.logo?.thumbnailUrl.flatMap(URL.init(string:)),
                webURL: mod.links?.websiteUrl.flatMap(URL.init(string:))
            )
        }
    }

    public func compatibleVersions(
        projectID: String,
        kind: ContentKind,
        gameVersion: String,
        loader: LoaderConfiguration.LoaderType?
    ) async throws -> [ModProjectVersion] {
        guard configuration.isConfigured else {
            throw ModError.curseForgeAPIKeyMissing
        }

        let filesURL = configuration.baseURL
            .appendingPathComponent("mods", isDirectory: true)
            .appendingPathComponent(projectID, isDirectory: true)
            .appendingPathComponent("files", isDirectory: false)
        guard var components = URLComponents(url: filesURL, resolvingAgainstBaseURL: false) else {
            throw ModError.invalidMetadata(provider: .curseforge, reason: "Invalid CurseForge files URL.")
        }

        var items: [URLQueryItem] = [URLQueryItem(name: "pageSize", value: "50")]
        let trimmedGameVersion = gameVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedGameVersion.isEmpty {
            items.append(URLQueryItem(name: "gameVersion", value: trimmedGameVersion))
        }
        if kind == .mod, let loaderType = Self.curseForgeLoaderType(for: loader) {
            items.append(URLQueryItem(name: "modLoaderType", value: String(loaderType)))
        }
        components.queryItems = items

        guard let url = components.url else {
            throw ModError.invalidMetadata(provider: .curseforge, reason: "Unable to encode CurseForge files URL.")
        }

        let response = try await performGET(url: url)
        do {
            let decoded = try MojangJSONDecoder.makeDecoder().decode(CurseForgeFilesResponse.self, from: response.data)
            return decoded.data.map { $0.toDomain(defaultProjectID: projectID) }
        } catch {
            throw ModError.invalidMetadata(provider: .curseforge, reason: error.localizedDescription)
        }
    }

    public func version(id: String, projectID: String?) async throws -> ModProjectVersion {
        guard configuration.isConfigured else {
            throw ModError.curseForgeAPIKeyMissing
        }
        guard let projectID, !projectID.isEmpty else {
            throw ModError.dependencyResolutionFailed(
                projectID: id,
                reason: "CurseForge requires a mod project ID alongside file ID."
            )
        }

        let url = configuration.baseURL
            .appendingPathComponent("mods", isDirectory: true)
            .appendingPathComponent(projectID, isDirectory: true)
            .appendingPathComponent("files", isDirectory: true)
            .appendingPathComponent(id, isDirectory: false)

        let response = try await performGET(url: url)
        do {
            let decoded = try MojangJSONDecoder.makeDecoder().decode(CurseForgeSingleFileResponse.self, from: response.data)
            return decoded.data.toDomain(defaultProjectID: projectID)
        } catch {
            throw ModError.invalidMetadata(provider: .curseforge, reason: error.localizedDescription)
        }
    }

    private func performGET(url: URL) async throws -> HTTPResponse {
        let request = HTTPRequest(
            url: url,
            headers: [
                "x-api-key": configuration.apiKey,
                "Accept": "application/json",
            ]
        )
        let response = try await httpClient.data(for: request)
        guard (200..<300).contains(response.statusCode) else {
            throw ModError.httpFailure(provider: .curseforge, statusCode: response.statusCode)
        }
        return response
    }

    private static func classID(for kind: ContentKind) -> Int {
        switch kind {
        case .mod: 6
        case .resourcePack: 12
        case .shaderPack: 6552
        }
    }

    private static func curseForgeLoaderType(for loader: LoaderConfiguration.LoaderType?) -> Int? {
        switch loader {
        case .forge: 1
        case .fabric: 4
        case .quilt: 5
        case .neoforge: 6
        case .vanilla, .none: nil
        }
    }
}

private struct CurseForgeSearchResponse: Decodable {
    struct ModDTO: Decodable {
        struct AuthorDTO: Decodable { let name: String }
        struct LogoDTO: Decodable { let thumbnailUrl: String? }
        struct LinksDTO: Decodable { let websiteUrl: String? }

        let id: Int
        let name: String
        let slug: String
        let summary: String?
        let downloadCount: Int?
        let authors: [AuthorDTO]?
        let logo: LogoDTO?
        let links: LinksDTO?
    }

    let data: [ModDTO]
}

private struct CurseForgeFilesResponse: Decodable {
    let data: [CurseForgeFileDTO]
}

private struct CurseForgeSingleFileResponse: Decodable {
    let data: CurseForgeFileDTO
}

private struct CurseForgeFileDTO: Decodable {
    struct HashDTO: Decodable {
        let value: String
        let algo: Int
    }

    struct DependencyDTO: Decodable {
        let modId: Int
        let relationType: Int
    }

    let id: Int
    let modId: Int?
    let displayName: String?
    let fileName: String
    let downloadUrl: String?
    let fileLength: Int?
    let fileDate: Date?
    let hashes: [HashDTO]?
    let gameVersions: [String]?
    let dependencies: [DependencyDTO]?

    func toDomain(defaultProjectID: String) -> ModProjectVersion {
        let sha1 = hashes?.first(where: { $0.algo == 1 })?.value
        let resolvedURL: URL? = if let raw = downloadUrl?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            URL(string: raw)
        } else {
            nil
        }

        let file = ModReleaseFile(
            filename: fileName,
            url: resolvedURL,
            size: fileLength,
            sha1: sha1,
            sha512: nil,
            isPrimary: true
        )

        let mappedDeps: [ModDependency] = (dependencies ?? []).map { dep in
            let type: ModDependency.DependencyType = switch dep.relationType {
            case 3: .required
            case 5: .incompatible
            case 1, 6: .embedded
            default: .optional
            }
            return ModDependency(projectID: String(dep.modId), versionID: nil, dependencyType: type)
        }

        return ModProjectVersion(
            id: String(id),
            provider: .curseforge,
            projectID: modId.map(String.init) ?? defaultProjectID,
            name: displayName ?? fileName,
            versionNumber: displayName ?? fileName,
            gameVersions: gameVersions ?? [],
            loaders: [],
            files: [file],
            dependencies: mappedDeps,
            publishedAt: fileDate
        )
    }
}
