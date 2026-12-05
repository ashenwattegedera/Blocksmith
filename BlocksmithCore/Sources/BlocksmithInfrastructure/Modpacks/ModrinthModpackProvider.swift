import Foundation
import BlocksmithDomain

/// `ModpackProvider` client integrating Modrinth's v2 modpack search, versions, and `.mrpack` downloads.
public final class ModrinthModpackProvider: ModpackProvider, Sendable {
    public let providerType: ModpackProviderType = .modrinth
    public let isConfigured: Bool = true

    private let httpClient: HTTPClient
    private let downloader: Downloading
    private let paths: StoragePaths
    private let baseURL: URL
    private let logger: AppLogging

    public init(
        httpClient: HTTPClient,
        downloader: Downloading,
        paths: StoragePaths,
        baseURL: URL = ModrinthAPIClient.defaultBaseURL,
        logger: AppLogging
    ) {
        self.httpClient = httpClient
        self.downloader = downloader
        self.paths = paths
        self.baseURL = baseURL
        self.logger = logger
    }

    public func search(query: String) async throws -> [Modpack] {
        let facetsData = try JSONEncoder().encode([["project_type:modpack"]])
        let facetsString = String(decoding: facetsData, as: UTF8.self)

        guard var components = URLComponents(
            url: baseURL.appendingPathComponent("search", isDirectory: false),
            resolvingAgainstBaseURL: false
        ) else {
            throw ModpackError.httpFailure(provider: .modrinth, statusCode: 0)
        }

        var queryItems = [
            URLQueryItem(name: "facets", value: facetsString),
            URLQueryItem(name: "limit", value: "20"),
        ]
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            queryItems.append(URLQueryItem(name: "query", value: trimmed))
        }
        components.queryItems = queryItems

        guard let url = components.url else {
            throw ModpackError.httpFailure(provider: .modrinth, statusCode: 0)
        }

        logger.debug("Searching Modrinth modpacks for \"\(trimmed)\"", category: .modpacks)
        let response = try await httpClient.data(for: HTTPRequest(url: url))
        guard (200..<300).contains(response.statusCode) else {
            throw ModpackError.httpFailure(provider: .modrinth, statusCode: response.statusCode)
        }

        let decoded: ModrinthPackSearchResponse
        do {
            decoded = try JSONDecoder().decode(ModrinthPackSearchResponse.self, from: response.data)
        } catch {
            throw ModpackError.invalidManifest(format: .modrinthMrpack, reason: error.localizedDescription)
        }

        return decoded.hits.map { hit in
            Modpack(
                provider: .modrinth,
                projectID: hit.projectId,
                slug: hit.slug,
                title: hit.title,
                summary: hit.description,
                author: hit.author ?? "Unknown",
                downloadCount: hit.downloads,
                iconURL: hit.iconUrl.flatMap(URL.init(string:)),
                webURL: URL(string: "https://modrinth.com/modpack/\(hit.slug)")
            )
        }
    }

    public func getVersions(for modpack: Modpack) async throws -> [ModpackVersion] {
        let encodedID = modpack.projectID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? modpack.projectID
        let url = baseURL
            .appendingPathComponent("project", isDirectory: true)
            .appendingPathComponent(encodedID, isDirectory: true)
            .appendingPathComponent("version", isDirectory: false)

        logger.debug("Fetching Modrinth modpack versions for \(modpack.projectID)", category: .modpacks)
        let response = try await httpClient.data(for: HTTPRequest(url: url))
        if response.statusCode == 404 {
            return []
        }
        guard (200..<300).contains(response.statusCode) else {
            throw ModpackError.httpFailure(provider: .modrinth, statusCode: response.statusCode)
        }

        let dtos: [ModrinthPackVersionDTO]
        do {
            dtos = try MojangJSONDecoder.makeDecoder().decode([ModrinthPackVersionDTO].self, from: response.data)
        } catch {
            throw ModpackError.invalidManifest(format: .modrinthMrpack, reason: error.localizedDescription)
        }

        return dtos.compactMap { $0.toDomain(projectID: modpack.projectID) }
    }

    public func download(_ version: ModpackVersion) async throws -> URL {
        guard let url = version.downloadURL else {
            throw ModpackError.externalDownloadRequired(projectName: version.name, url: nil)
        }

        let safeFilename = try ContentFilenameValidator.validate(version.filename)
        let destinationURL = paths.cacheDirectory
            .appendingPathComponent("modpacks", isDirectory: true)
            .appendingPathComponent("modrinth", isDirectory: true)
            .appendingPathComponent(version.projectID, isDirectory: true)
            .appendingPathComponent("\(version.id)-\(safeFilename)", isDirectory: false)

        let result = try await downloader.download(
            DownloadRequest(
                title: version.name,
                subtitle: "Modrinth Modpack",
                category: .modpack,
                url: url,
                destinationURL: destinationURL,
                expectedSHA1: version.sha1,
                expectedSHA512: version.sha512,
                expectedSize: version.fileSize
            )
        )
        return result.destinationURL
    }
}

private struct ModrinthPackSearchResponse: Decodable {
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

private struct ModrinthPackVersionDTO: Decodable {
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

    let id: String
    let name: String
    let versionNumber: String
    let gameVersions: [String]?
    let loaders: [String]?
    let files: [FileDTO]
    let datePublished: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case versionNumber = "version_number"
        case gameVersions = "game_versions"
        case loaders
        case files
        case datePublished = "date_published"
    }

    func toDomain(projectID: String) -> ModpackVersion? {
        guard let primaryFile = files.first(where: { $0.primary == true }) ?? files.first else {
            return nil
        }
        let parsedLoaders = (loaders ?? []).compactMap { LoaderConfiguration.LoaderType(rawValue: $0.lowercased()) }
        return ModpackVersion(
            id: id,
            provider: .modrinth,
            projectID: projectID,
            name: name,
            versionNumber: versionNumber,
            gameVersions: gameVersions ?? [],
            loaders: parsedLoaders,
            downloadURL: primaryFile.url.flatMap(URL.init(string:)),
            filename: primaryFile.filename,
            fileSize: primaryFile.size,
            sha1: primaryFile.hashes?.sha1,
            sha512: primaryFile.hashes?.sha512,
            publishedAt: datePublished
        )
    }
}
