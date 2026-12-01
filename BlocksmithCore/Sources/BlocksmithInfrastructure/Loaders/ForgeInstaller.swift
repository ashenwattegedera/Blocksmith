import Foundation
import BlocksmithDomain

/// `ModLoaderInstalling` adapter handling Minecraft Forge installer metadata and client processors.
public final class ForgeInstaller: ModLoaderInstalling, Sendable {
    public static let defaultMavenBaseURL = URL(string: "https://maven.minecraftforge.net")!
    public static let defaultPromotionsURL = URL(string: "https://files.minecraftforge.net/net/minecraftforge/forge/promotions_slim.json")!

    public let loaderType: LoaderConfiguration.LoaderType = .forge
    private let httpClient: HTTPClient
    private let mavenBaseURL: URL
    private let promotionsURL: URL
    private let support: ForgeInstallerSupport
    private let logger: AppLogging

    public init(
        httpClient: HTTPClient,
        javaResolver: JavaRuntimeResolving,
        subprocessRunner: SubprocessRunning = FoundationSubprocessRunner(),
        unzipExecutableURL: URL = URL(fileURLWithPath: "/usr/bin/unzip"),
        mavenBaseURL: URL = ForgeInstaller.defaultMavenBaseURL,
        promotionsURL: URL = ForgeInstaller.defaultPromotionsURL,
        logger: AppLogging
    ) {
        self.httpClient = httpClient
        self.mavenBaseURL = mavenBaseURL
        self.promotionsURL = promotionsURL
        self.support = ForgeInstallerSupport(
            httpClient: httpClient,
            javaResolver: javaResolver,
            subprocessRunner: subprocessRunner,
            unzipExecutableURL: unzipExecutableURL,
            logger: logger
        )
        self.logger = logger
    }

    public func availableVersions(
        for minecraftVersion: String,
        forceRefresh: Bool
    ) async throws -> [LoaderVersion] {
        let metadataURL = mavenBaseURL
            .appendingPathComponent("net/minecraftforge/forge/maven-metadata.xml", isDirectory: false)

        logger.debug("Fetching Forge maven-metadata.xml for Minecraft \(minecraftVersion)", category: .loaders)
        let response = try await httpClient.data(for: HTTPRequest(url: metadataURL))
        guard (200..<300).contains(response.statusCode) else {
            throw LoaderError.httpFailure(loader: .forge, statusCode: response.statusCode)
        }

        let allVersions: [String]
        do {
            allVersions = try MavenMetadataParser.parseVersions(from: response.data)
        } catch {
            throw LoaderError.invalidMetadata(loader: .forge, reason: error.localizedDescription)
        }

        let prefix = "\(minecraftVersion)-"
        let matching = allVersions
            .filter { $0.hasPrefix(prefix) }
            .map { String($0.dropFirst(prefix.count)) }
            .reversed()

        let promotions = await fetchPromotions(for: minecraftVersion)

        return matching.map { forgeVersion in
            let isRecommended = (promotions.recommended == forgeVersion)
            return LoaderVersion(
                loaderType: .forge,
                version: forgeVersion,
                gameVersion: minecraftVersion,
                isStable: true,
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
        let trimmed = loaderVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw LoaderError.missingLoaderVersion(.forge)
        }

        let fullVersion = trimmed.hasPrefix("\(minecraftVersion)-")
            ? trimmed
            : "\(minecraftVersion)-\(trimmed)"
        let installerFileName = "forge-\(fullVersion)-installer.jar"
        let installerURL = mavenBaseURL
            .appendingPathComponent("net/minecraftforge/forge", isDirectory: true)
            .appendingPathComponent(fullVersion, isDirectory: true)
            .appendingPathComponent(installerFileName, isDirectory: false)

        logger.info("Fetching Forge installer \(fullVersion)", category: .loaders)
        return try await support.prepareInstallerArchive(
            loader: .forge,
            installerURL: installerURL,
            installerFileName: installerFileName,
            expectedGameVersion: minecraftVersion,
            requestedVersion: trimmed,
            stagingDirectoryURL: stagingDirectoryURL
        )
    }

    public func finalizeInstallation(
        _ prepared: LoaderPreparedInstallation,
        clientJARURL: URL,
        librariesRootURL: URL,
        stagingDirectoryURL: URL
    ) async throws {
        try await support.finalizeInstaller(
            prepared,
            loader: .forge,
            clientJARURL: clientJARURL,
            librariesRootURL: librariesRootURL
        )
    }

    private func fetchPromotions(for minecraftVersion: String) async -> (recommended: String?, latest: String?) {
        guard let response = try? await httpClient.data(for: HTTPRequest(url: promotionsURL)),
              (200..<300).contains(response.statusCode),
              let decoded = try? JSONDecoder().decode(ForgePromotionsResponse.self, from: response.data)
        else {
            return (nil, nil)
        }
        return (
            decoded.promos["\(minecraftVersion)-recommended"],
            decoded.promos["\(minecraftVersion)-latest"]
        )
    }
}

private struct ForgePromotionsResponse: Decodable {
    let promos: [String: String]
}
