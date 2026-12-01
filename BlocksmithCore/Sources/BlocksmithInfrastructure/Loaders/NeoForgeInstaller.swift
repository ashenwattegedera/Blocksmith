import Foundation
import BlocksmithDomain

/// `ModLoaderInstalling` adapter handling NeoForge installer metadata and client processors.
public final class NeoForgeInstaller: ModLoaderInstalling, Sendable {
    public static let defaultMavenBaseURL = URL(string: "https://maven.neoforged.net/releases")!

    public let loaderType: LoaderConfiguration.LoaderType = .neoforge
    private let httpClient: HTTPClient
    private let mavenBaseURL: URL
    private let support: ForgeInstallerSupport
    private let logger: AppLogging

    public init(
        httpClient: HTTPClient,
        javaResolver: JavaRuntimeResolving,
        subprocessRunner: SubprocessRunning = FoundationSubprocessRunner(),
        unzipExecutableURL: URL = URL(fileURLWithPath: "/usr/bin/unzip"),
        mavenBaseURL: URL = NeoForgeInstaller.defaultMavenBaseURL,
        logger: AppLogging
    ) {
        self.httpClient = httpClient
        self.mavenBaseURL = mavenBaseURL
        self.support = ForgeInstallerSupport(
            httpClient: httpClient,
            javaResolver: javaResolver,
            subprocessRunner: subprocessRunner,
            unzipExecutableURL: unzipExecutableURL,
            logger: logger
        )
        self.logger = logger
    }

    /// Maps a Minecraft version string (e.g. `"1.21.4"`, `"1.21"`) to the NeoForge version prefix (`"21.4."`, `"21.0."`).
    public static func neoForgeVersionPrefix(for minecraftVersion: String) -> String? {
        let components = minecraftVersion
            .split(separator: ".")
            .compactMap { Int($0.prefix(while: \.isNumber)) }

        guard components.count >= 2 else {
            return nil
        }

        // NeoForge began on Minecraft 1.20.2+ with `20.2.x`; major = 1.<minor>[.<patch>] -> `<minor>.<patch>.`.
        let minor = components[1]
        let patch = components.count >= 3 ? components[2] : 0
        guard minor >= 20 else {
            return nil
        }
        return "\(minor).\(patch)."
    }

    public func availableVersions(
        for minecraftVersion: String,
        forceRefresh: Bool
    ) async throws -> [LoaderVersion] {
        guard let prefix = Self.neoForgeVersionPrefix(for: minecraftVersion) else {
            return []
        }

        let metadataURL = mavenBaseURL
            .appendingPathComponent("net/neoforged/neoforge/maven-metadata.xml", isDirectory: false)

        logger.debug("Fetching NeoForge maven-metadata.xml for Minecraft \(minecraftVersion)", category: .loaders)
        let response = try await httpClient.data(for: HTTPRequest(url: metadataURL))
        guard (200..<300).contains(response.statusCode) else {
            throw LoaderError.httpFailure(loader: .neoforge, statusCode: response.statusCode)
        }

        let allVersions: [String]
        do {
            allVersions = try MavenMetadataParser.parseVersions(from: response.data)
        } catch {
            throw LoaderError.invalidMetadata(loader: .neoforge, reason: error.localizedDescription)
        }

        let matching = Array(allVersions.filter { $0.hasPrefix(prefix) }.reversed())
        var assignedRecommended = false
        return matching.map { version in
            let lowered = version.lowercased()
            let isStable = !lowered.contains("beta") && !lowered.contains("alpha")
            let isRecommended: Bool
            if !assignedRecommended && isStable {
                assignedRecommended = true
                isRecommended = true
            } else {
                isRecommended = false
            }

            return LoaderVersion(
                loaderType: .neoforge,
                version: version,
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
        let trimmed = loaderVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw LoaderError.missingLoaderVersion(.neoforge)
        }

        let installerFileName = "neoforge-\(trimmed)-installer.jar"
        let installerURL = mavenBaseURL
            .appendingPathComponent("net/neoforged/neoforge", isDirectory: true)
            .appendingPathComponent(trimmed, isDirectory: true)
            .appendingPathComponent(installerFileName, isDirectory: false)

        logger.info("Fetching NeoForge installer \(trimmed)", category: .loaders)
        return try await support.prepareInstallerArchive(
            loader: .neoforge,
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
            loader: .neoforge,
            clientJARURL: clientJARURL,
            librariesRootURL: librariesRootURL
        )
    }
}
