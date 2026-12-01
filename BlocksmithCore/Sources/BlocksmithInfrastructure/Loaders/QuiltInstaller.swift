import Foundation
import BlocksmithDomain

/// `ModLoaderInstalling` adapter integrating the Quilt Meta v3 API.
public final class QuiltInstaller: ModLoaderInstalling, Sendable {
    public static let defaultBaseURL = URL(string: "https://meta.quiltmc.org/v3")!

    public let loaderType: LoaderConfiguration.LoaderType = .quilt
    private let httpClient: HTTPClient
    private let baseURL: URL
    private let logger: AppLogging

    public init(
        httpClient: HTTPClient,
        baseURL: URL = QuiltInstaller.defaultBaseURL,
        logger: AppLogging
    ) {
        self.httpClient = httpClient
        self.baseURL = baseURL
        self.logger = logger
    }

    public func availableVersions(
        for minecraftVersion: String,
        forceRefresh: Bool
    ) async throws -> [LoaderVersion] {
        let encodedGame = minecraftVersion.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? minecraftVersion
        let url = baseURL
            .appendingPathComponent("versions", isDirectory: true)
            .appendingPathComponent("loader", isDirectory: true)
            .appendingPathComponent(encodedGame, isDirectory: false)

        logger.debug("Fetching Quilt loader versions for Minecraft \(minecraftVersion)", category: .loaders)
        let response = try await httpClient.data(for: HTTPRequest(url: url))
        if response.statusCode == 400 || response.statusCode == 404 {
            return []
        }
        guard (200..<300).contains(response.statusCode) else {
            throw LoaderError.httpFailure(loader: .quilt, statusCode: response.statusCode)
        }

        let entries: [QuiltLoaderEntry]
        do {
            entries = try JSONDecoder().decode([QuiltLoaderEntry].self, from: response.data)
        } catch {
            throw LoaderError.invalidMetadata(loader: .quilt, reason: error.localizedDescription)
        }

        var assignedRecommended = false
        return entries.map { entry in
            let lowered = entry.loader.version.lowercased()
            let isStable = !lowered.contains("beta") && !lowered.contains("alpha")
            let isRecommended: Bool
            if !assignedRecommended && isStable {
                assignedRecommended = true
                isRecommended = true
            } else {
                isRecommended = false
            }

            return LoaderVersion(
                loaderType: .quilt,
                version: entry.loader.version,
                gameVersion: minecraftVersion,
                isStable: isStable,
                isRecommended: isRecommended
            )
        }
    }

    public func prepareInstallation(
        for minecraftVersion: String,
        loaderVersion: String,
        stagingDirectoryURL: URL,
        forceRefresh: Bool
    ) async throws -> LoaderPreparedInstallation {
        let trimmedLoader = loaderVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedLoader.isEmpty else {
            throw LoaderError.missingLoaderVersion(.quilt)
        }

        let encodedGame = minecraftVersion.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? minecraftVersion
        let encodedLoader = trimmedLoader.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? trimmedLoader
        let url = baseURL
            .appendingPathComponent("versions", isDirectory: true)
            .appendingPathComponent("loader", isDirectory: true)
            .appendingPathComponent(encodedGame, isDirectory: true)
            .appendingPathComponent(encodedLoader, isDirectory: true)
            .appendingPathComponent("profile", isDirectory: true)
            .appendingPathComponent("json", isDirectory: false)

        logger.info("Fetching Quilt profile for Minecraft \(minecraftVersion) / Quilt \(trimmedLoader)", category: .loaders)
        let response = try await httpClient.data(for: HTTPRequest(url: url))
        if response.statusCode == 404 {
            throw LoaderError.loaderVersionNotFound(loader: .quilt, version: trimmedLoader, gameVersion: minecraftVersion)
        }
        guard (200..<300).contains(response.statusCode) else {
            throw LoaderError.httpFailure(loader: .quilt, statusCode: response.statusCode)
        }

        do {
            let profile = try MojangJSONDecoder.makeDecoder().decode(MinecraftVersionMetadata.self, from: response.data)
            return LoaderPreparedInstallation(childMetadata: profile)
        } catch {
            throw LoaderError.invalidMetadata(loader: .quilt, reason: error.localizedDescription)
        }
    }
}

private struct QuiltLoaderEntry: Decodable {
    struct LoaderInfo: Decodable {
        let version: String
    }

    let loader: LoaderInfo
}
