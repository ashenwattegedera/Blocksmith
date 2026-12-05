import Foundation
import BlocksmithDomain

/// `ModProviding` client integrating the Modrinth v2 API.
public final class ModrinthAPIClient: ModProviding, Sendable {
    public static let defaultBaseURL = URL(string: "https://api.modrinth.com/v2")!

    public let providerType: ModProviderType = .modrinth
    public let isConfigured: Bool = true
    private let httpClient: HTTPClient
    private let baseURL: URL
    private let logger: AppLogging

    public init(
        httpClient: HTTPClient,
        baseURL: URL = ModrinthAPIClient.defaultBaseURL,
        logger: AppLogging
    ) {
        self.httpClient = httpClient
        self.baseURL = baseURL
        self.logger = logger
    }

    public func search(_ query: ModSearchQuery) async throws -> [ModSearchResult] {
        var facets: [[String]] = [["project_type:\(Self.modrinthProjectType(for: query.kind))"]]
        let trimmedGameVersion = query.gameVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedGameVersion.isEmpty {
            facets.append(["versions:\(trimmedGameVersion)"])
        }
        if query.kind == .mod, let loader = query.loader, loader.isModded {
            facets.append(["categories:\(loader.rawValue)"])
        }

        let facetsData = try JSONEncoder().encode(facets)
        let facetsString = String(decoding: facetsData, as: UTF8.self)

        guard var components = URLComponents(
            url: baseURL.appendingPathComponent("search", isDirectory: false),
            resolvingAgainstBaseURL: false
        ) else {
            throw ModError.invalidMetadata(provider: .modrinth, reason: "Invalid search URL.")
        }

        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "facets", value: facetsString),
            URLQueryItem(name: "limit", value: String(max(1, min(100, query.limit)))),
            URLQueryItem(name: "offset", value: String(max(0, query.offset))),
        ]
        let trimmedQuery = query.query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedQuery.isEmpty {
            queryItems.append(URLQueryItem(name: "query", value: trimmedQuery))
        }
        components.queryItems = queryItems

        guard let url = components.url else {
            throw ModError.invalidMetadata(provider: .modrinth, reason: "Unable to encode search query.")
        }

        logger.debug("Searching Modrinth (\(query.kind.rawValue)) for \"\(trimmedQuery)\"", category: .mods)
        let response = try await httpClient.data(for: HTTPRequest(url: url))
        guard (200..<300).contains(response.statusCode) else {
            throw ModError.httpFailure(provider: .modrinth, statusCode: response.statusCode)
        }

        let decoded: ModrinthSearchResponse
        do {
            decoded = try JSONDecoder().decode(ModrinthSearchResponse.self, from: response.data)
        } catch {
            throw ModError.invalidMetadata(provider: .modrinth, reason: error.localizedDescription)
        }

        return decoded.hits.map { hit in
            let webPath = Self.modrinthProjectType(for: query.kind)
            return ModSearchResult(
                provider: .modrinth,
                projectID: hit.projectId,
                slug: hit.slug,
                title: hit.title,
                summary: hit.description,
                author: hit.author ?? "Unknown",
                kind: query.kind,
                downloadCount: hit.downloads,
                iconURL: hit.iconUrl.flatMap(URL.init(string:)),
                webURL: URL(string: "https://modrinth.com/\(webPath)/\(hit.slug)")
            )
        }
    }

    public func compatibleVersions(
        projectID: String,
        kind: ContentKind,
        gameVersion: String,
        loader: LoaderConfiguration.LoaderType?
    ) async throws -> [ModProjectVersion] {
        let encodedProjectID = projectID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? projectID
        let versionsURL = baseURL
            .appendingPathComponent("project", isDirectory: true)
            .appendingPathComponent(encodedProjectID, isDirectory: true)
            .appendingPathComponent("version", isDirectory: false)

        guard var components = URLComponents(url: versionsURL, resolvingAgainstBaseURL: false) else {
            throw ModError.invalidMetadata(provider: .modrinth, reason: "Invalid project version URL.")
        }

        var queryItems: [URLQueryItem] = []
        let trimmedGameVersion = gameVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedGameVersion.isEmpty {
            let encoded = try String(decoding: JSONEncoder().encode([trimmedGameVersion]), as: UTF8.self)
            queryItems.append(URLQueryItem(name: "game_versions", value: encoded))
        }
        if kind == .mod, let loader, loader.isModded {
            let encoded = try String(decoding: JSONEncoder().encode([loader.rawValue]), as: UTF8.self)
            queryItems.append(URLQueryItem(name: "loaders", value: encoded))
        }
        components.queryItems = queryItems.isEmpty ? nil : queryItems

        guard let url = components.url else {
            throw ModError.invalidMetadata(provider: .modrinth, reason: "Unable to compose version URL.")
        }

        logger.debug("Fetching Modrinth versions for project \(projectID)", category: .mods)
        let response = try await httpClient.data(for: HTTPRequest(url: url))
        if response.statusCode == 404 {
            return []
        }
        guard (200..<300).contains(response.statusCode) else {
            throw ModError.httpFailure(provider: .modrinth, statusCode: response.statusCode)
        }

        do {
            let dtos = try MojangJSONDecoder.makeDecoder().decode([ModrinthVersionDTO].self, from: response.data)
            return dtos.map { $0.toDomain() }
        } catch {
            throw ModError.invalidMetadata(provider: .modrinth, reason: error.localizedDescription)
        }
    }

    public func version(id: String, projectID: String?) async throws -> ModProjectVersion {
        let encodedID = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        let url = baseURL
            .appendingPathComponent("version", isDirectory: true)
            .appendingPathComponent(encodedID, isDirectory: false)

        let response = try await httpClient.data(for: HTTPRequest(url: url))
        guard (200..<300).contains(response.statusCode) else {
            throw ModError.httpFailure(provider: .modrinth, statusCode: response.statusCode)
        }

        do {
            let dto = try MojangJSONDecoder.makeDecoder().decode(ModrinthVersionDTO.self, from: response.data)
            return dto.toDomain()
        } catch {
            throw ModError.invalidMetadata(provider: .modrinth, reason: error.localizedDescription)
        }
    }

    private static func modrinthProjectType(for kind: ContentKind) -> String {
        switch kind {
        case .mod: "mod"
        case .resourcePack: "resourcepack"
        case .shaderPack: "shader"
        }
    }
}

private struct ModrinthSearchResponse: Decodable {
    struct Hit: Decodable {
        let projectId: String
        let slug: String
        let title: String
        let description: String
        let author: String?
        let downloads: Int
        let iconUrl: String?

        enum CodingKeys: String, CodingKey {
            case projectId = "project_id"
            case slug
            case title
            case description
            case author
            case downloads
            case iconUrl = "icon_url"
        }
    }

    let hits: [Hit]
}

private struct ModrinthVersionDTO: Decodable {
    struct FileDTO: Decodable {
        struct HashesDTO: Decodable {
            let sha1: String?
            let sha512: String?
        }

        let url: String?
        let filename: String
        let primary: Bool?
        let size: Int?
        let hashes: HashesDTO?
    }

    struct DependencyDTO: Decodable {
        let projectId: String?
        let versionId: String?
        let dependencyType: String

        enum CodingKeys: String, CodingKey {
            case projectId = "project_id"
            case versionId = "version_id"
            case dependencyType = "dependency_type"
        }
    }

    let id: String
    let projectId: String
    let name: String
    let versionNumber: String
    let gameVersions: [String]?
    let loaders: [String]?
    let files: [FileDTO]
    let dependencies: [DependencyDTO]?
    let datePublished: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case projectId = "project_id"
        case name
        case versionNumber = "version_number"
        case gameVersions = "game_versions"
        case loaders
        case files
        case dependencies
        case datePublished = "date_published"
    }

    func toDomain() -> ModProjectVersion {
        let domainFiles = files.map { file in
            ModReleaseFile(
                filename: file.filename,
                url: file.url.flatMap(URL.init(string:)),
                size: file.size,
                sha1: file.hashes?.sha1,
                sha512: file.hashes?.sha512,
                isPrimary: file.primary ?? true
            )
        }
        let domainDeps: [ModDependency] = (dependencies ?? []).compactMap { dep in
            guard let projectId = dep.projectId, !projectId.isEmpty else { return nil }
            let type: ModDependency.DependencyType = switch dep.dependencyType.lowercased() {
            case "required": .required
            case "optional": .optional
            case "incompatible": .incompatible
            case "embedded": .embedded
            default: .optional
            }
            return ModDependency(projectID: projectId, versionID: dep.versionId, dependencyType: type)
        }
        let parsedLoaders = (loaders ?? []).compactMap { LoaderConfiguration.LoaderType(rawValue: $0.lowercased()) }

        return ModProjectVersion(
            id: id,
            provider: .modrinth,
            projectID: projectId,
            name: name,
            versionNumber: versionNumber,
            gameVersions: gameVersions ?? [],
            loaders: parsedLoaders,
            files: domainFiles,
            dependencies: domainDeps,
            publishedAt: datePublished
        )
    }
}
