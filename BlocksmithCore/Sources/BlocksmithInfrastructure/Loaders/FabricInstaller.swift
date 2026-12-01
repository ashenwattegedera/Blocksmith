import Foundation
import BlocksmithDomain

/// `ModLoaderInstalling` adapter integrating the Fabric Meta v2 API.
public final class FabricInstaller: ModLoaderInstalling, Sendable {
    public static let defaultBaseURL = URL(string: "https://meta.fabricmc.net/v2")!

    public let loaderType: LoaderConfiguration.LoaderType = .fabric
    private let httpClient: HTTPClient
    private let baseURL: URL
    private let logger: AppLogging

    public init(
        httpClient: HTTPClient,
        baseURL: URL = FabricInstaller.defaultBaseURL,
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
        let encodedGameVersion = minecraftVersion.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? minecraftVersion
        let url = baseURL
            .appendingPathComponent("versions", isDirectory: true)
            .appendingPathComponent("loader", isDirectory: true)
            .appendingPathComponent(encodedGameVersion, isDirectory: false)

        logger.debug("Fetching Fabric loader versions for Minecraft \(minecraftVersion)", category: .loaders)
        let response = try await httpClient.data(for: HTTPRequest(url: url))
        if response.statusCode == 400 || response.statusCode == 404 {
            return []
        }
        guard (200..<300).contains(response.statusCode) else {
            throw LoaderError.httpFailure(loader: .fabric, statusCode: response.statusCode)
        }

        let entries: [FabricLoaderEntry]
        do {
            entries = try JSONDecoder().decode([FabricLoaderEntry].self, from: response.data)
        } catch {
            throw LoaderError.invalidMetadata(loader: .fabric, reason: error.localizedDescription)
        }

        var assignedRecommended = false
        return entries.map { entry in
            let isStable = entry.loader.stable ?? !entry.loader.version.lowercased().contains("beta")
            let isRecommended: Bool
            if !assignedRecommended && isStable {
                assignedRecommended = true
                isRecommended = true
            } else {
                isRecommended = false
            }

            return LoaderVersion(
                loaderType: .fabric,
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
            throw LoaderError.missingLoaderVersion(.fabric)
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

        logger.info("Fetching Fabric profile for Minecraft \(minecraftVersion) / Fabric \(trimmedLoader)", category: .loaders)
        let response = try await httpClient.data(for: HTTPRequest(url: url))
        if response.statusCode == 404 {
            throw LoaderError.loaderVersionNotFound(loader: .fabric, version: trimmedLoader, gameVersion: minecraftVersion)
        }
        guard (200..<300).contains(response.statusCode) else {
            throw LoaderError.httpFailure(loader: .fabric, statusCode: response.statusCode)
        }

        do {
            let profile = try MojangJSONDecoder.makeDecoder().decode(MinecraftVersionMetadata.self, from: response.data)
            return LoaderPreparedInstallation(childMetadata: profile)
        } catch {
            throw LoaderError.invalidMetadata(loader: .fabric, reason: error.localizedDescription)
        }
    }
}

private struct FabricLoaderEntry: Decodable {
    struct LoaderInfo: Decodable {
        let version: String
        let stable: Bool?
    }

    let loader: LoaderInfo
}
