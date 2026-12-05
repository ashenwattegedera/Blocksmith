import Foundation
import BlocksmithDomain

/// `ModpackProvider` & CurseForge manifest file resolver integrating CurseForge Core v1 (`classId=4471`).
public final class CurseForgeModpackProvider: ModpackProvider, CurseForgeModpackFileResolving, Sendable {
    public static let modpacksClassID = 4471

    public let providerType: ModpackProviderType = .curseforge
    public var isConfigured: Bool { configuration.isConfigured }

    private let httpClient: HTTPClient
    private let downloader: Downloading
    private let paths: StoragePaths
    private let configuration: CurseForgeConfiguration
    private let logger: AppLogging

    public init(
        httpClient: HTTPClient,
        downloader: Downloading,
        paths: StoragePaths,
        configuration: CurseForgeConfiguration,
        logger: AppLogging
    ) {
        self.httpClient = httpClient
        self.downloader = downloader
        self.paths = paths
        self.configuration = configuration
        self.logger = logger
    }

    public func search(query: String) async throws -> [Modpack] {
        guard configuration.isConfigured else {
            throw ModpackError.curseForgeAPIKeyMissing
        }

        let searchURL = configuration.baseURL
            .appendingPathComponent("mods", isDirectory: true)
            .appendingPathComponent("search", isDirectory: false)
        guard var components = URLComponents(url: searchURL, resolvingAgainstBaseURL: false) else {
            throw ModpackError.httpFailure(provider: .curseforge, statusCode: 0)
        }

        var items = [
            URLQueryItem(name: "gameId", value: String(CurseForgeConfiguration.minecraftGameID)),
            URLQueryItem(name: "classId", value: String(Self.modpacksClassID)),
            URLQueryItem(name: "pageSize", value: "20"),
        ]
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            items.append(URLQueryItem(name: "searchFilter", value: trimmed))
        }
        components.queryItems = items

        guard let url = components.url else {
            throw ModpackError.httpFailure(provider: .curseforge, statusCode: 0)
        }

        logger.debug("Searching CurseForge modpacks for \"\(trimmed)\"", category: .modpacks)
        let response = try await performGET(url: url)

        let decoded: CurseForgePackSearchResponse
        do {
            decoded = try JSONDecoder().decode(CurseForgePackSearchResponse.self, from: response.data)
        } catch {
            throw ModpackError.invalidManifest(format: .curseForgeZip, reason: error.localizedDescription)
        }

        return decoded.data.map { mod in
            Modpack(
                provider: .curseforge,
                projectID: String(mod.id),
                slug: mod.slug,
                title: mod.name,
                summary: mod.summary ?? "",
                author: mod.authors?.first?.name ?? "Unknown",
                downloadCount: mod.downloadCount ?? 0,
                iconURL: mod.logo?.thumbnailUrl.flatMap(URL.init(string:)),
                webURL: mod.links?.websiteUrl.flatMap(URL.init(string:))
            )
        }
    }

    public func getVersions(for modpack: Modpack) async throws -> [ModpackVersion] {
        guard configuration.isConfigured else {
            throw ModpackError.curseForgeAPIKeyMissing
        }

        let filesURL = configuration.baseURL
            .appendingPathComponent("mods", isDirectory: true)
            .appendingPathComponent(modpack.projectID, isDirectory: true)
            .appendingPathComponent("files", isDirectory: false)
        guard var components = URLComponents(url: filesURL, resolvingAgainstBaseURL: false) else {
            throw ModpackError.httpFailure(provider: .curseforge, statusCode: 0)
        }
        components.queryItems = [URLQueryItem(name: "pageSize", value: "50")]
        guard let url = components.url else {
            throw ModpackError.httpFailure(provider: .curseforge, statusCode: 0)
        }

        let response = try await performGET(url: url)
        let decoded: CurseForgePackFilesResponse
        do {
            decoded = try MojangJSONDecoder.makeDecoder().decode(CurseForgePackFilesResponse.self, from: response.data)
        } catch {
            throw ModpackError.invalidManifest(format: .curseForgeZip, reason: error.localizedDescription)
        }

        return decoded.data.map { file in
            file.toDomain(projectID: modpack.projectID)
        }
    }

    public func download(_ version: ModpackVersion) async throws -> URL {
        guard let url = version.downloadURL else {
            throw ModpackError.externalDownloadRequired(projectName: version.name, url: nil)
        }

        let safeFilename = try ContentFilenameValidator.validate(version.filename)
        let destinationURL = paths.cacheDirectory
            .appendingPathComponent("modpacks", isDirectory: true)
            .appendingPathComponent("curseforge", isDirectory: true)
            .appendingPathComponent(version.projectID, isDirectory: true)
            .appendingPathComponent("\(version.id)-\(safeFilename)", isDirectory: false)

        let result = try await downloader.download(
            DownloadRequest(
                title: version.name,
                subtitle: "CurseForge Modpack",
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

    public func resolveFile(projectID: Int, fileID: Int) async throws -> ModpackResolvedFile {
        guard configuration.isConfigured else {
            throw ModpackError.curseForgeAPIKeyMissing
        }

        let url = configuration.baseURL
            .appendingPathComponent("mods", isDirectory: true)
            .appendingPathComponent(String(projectID), isDirectory: true)
            .appendingPathComponent("files", isDirectory: true)
            .appendingPathComponent(String(fileID), isDirectory: false)

        let response = try await performGET(url: url)
        let decoded: CurseForgeSinglePackFileResponse
        do {
            decoded = try MojangJSONDecoder.makeDecoder().decode(CurseForgeSinglePackFileResponse.self, from: response.data)
        } catch {
            throw ModpackError.invalidManifest(format: .curseForgeZip, reason: error.localizedDescription)
        }

        let sha1 = decoded.data.hashes?.first(where: { $0.algo == 1 })?.value
        let resolvedURL: URL? = if let raw = decoded.data.downloadUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
                                   !raw.isEmpty {
            URL(string: raw)
        } else {
            nil
        }

        return ModpackResolvedFile(
            url: resolvedURL,
            filename: decoded.data.fileName,
            sha1: sha1,
            fileSize: decoded.data.fileLength,
            webURL: URL(string: "https://www.curseforge.com/minecraft/mc-mods/\(projectID)")
        )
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
            throw ModpackError.httpFailure(provider: .curseforge, statusCode: response.statusCode)
        }
        return response
    }
}

private struct CurseForgePackSearchResponse: Decodable {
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

private struct CurseForgePackFilesResponse: Decodable {
    let data: [CurseForgePackFileDTO]
}

private struct CurseForgeSinglePackFileResponse: Decodable {
    let data: CurseForgePackFileDTO
}

private struct CurseForgePackFileDTO: Decodable {
    struct HashDTO: Decodable {
        let value: String
        let algo: Int
    }

    let id: Int
    let displayName: String?
    let fileName: String
    let downloadUrl: String?
    let fileLength: Int?
    let fileDate: Date?
    let hashes: [HashDTO]?
    let gameVersions: [String]?

    func toDomain(projectID: String) -> ModpackVersion {
        let sha1 = hashes?.first(where: { $0.algo == 1 })?.value
        let resolvedURL: URL? = if let raw = downloadUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
                                   !raw.isEmpty {
            URL(string: raw)
        } else {
            nil
        }

        return ModpackVersion(
            id: String(id),
            provider: .curseforge,
            projectID: projectID,
            name: displayName ?? fileName,
            versionNumber: displayName ?? fileName,
            gameVersions: gameVersions ?? [],
            loaders: [],
            downloadURL: resolvedURL,
            filename: fileName,
            fileSize: fileLength,
            sha1: sha1,
            sha512: nil,
            publishedAt: fileDate
        )
    }
}
