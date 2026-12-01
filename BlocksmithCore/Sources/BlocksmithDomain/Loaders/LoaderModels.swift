import Foundation

/// Available mod loader version metadata returned by a `ModLoaderInstalling` adapter.
public struct LoaderVersion: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String { version }
    public let loaderType: LoaderConfiguration.LoaderType
    public let version: String
    public let gameVersion: String
    public let isStable: Bool
    public let isRecommended: Bool
    public let releaseDate: Date?

    public init(
        loaderType: LoaderConfiguration.LoaderType,
        version: String,
        gameVersion: String,
        isStable: Bool = true,
        isRecommended: Bool = false,
        releaseDate: Date? = nil
    ) {
        self.loaderType = loaderType
        self.version = version
        self.gameVersion = gameVersion
        self.isStable = isStable
        self.isRecommended = isRecommended
        self.releaseDate = releaseDate
    }

    /// Concise picker display label showing version and stability/recommended badge.
    public var displayLabel: String {
        if isRecommended {
            return "\(version) (Recommended)"
        } else if !isStable {
            return "\(version) (Beta)"
        }
        return version
    }
}

/// Optional Forge/NeoForge installer context carried from Stage 2 preparation to Stage 6 finalization.
public struct LoaderPostInstallContext: Sendable, Equatable {
    public let installProfile: ForgeInstallProfile
    public let extractedInstallerDirectoryURL: URL
    public let requiredJavaMajorVersion: Int

    public init(
        installProfile: ForgeInstallProfile,
        extractedInstallerDirectoryURL: URL,
        requiredJavaMajorVersion: Int
    ) {
        self.installProfile = installProfile
        self.extractedInstallerDirectoryURL = extractedInstallerDirectoryURL.standardizedFileURL
        self.requiredJavaMajorVersion = requiredJavaMajorVersion
    }
}

/// Result produced by `ModLoaderInstalling.prepareInstallation(...)` prior to merging and downloading artifacts.
public struct LoaderPreparedInstallation: Sendable, Equatable {
    public let childMetadata: MinecraftVersionMetadata?
    public let extraLibraries: [ResolvedLibrary]
    public let postInstallContext: LoaderPostInstallContext?

    public init(
        childMetadata: MinecraftVersionMetadata? = nil,
        extraLibraries: [ResolvedLibrary] = [],
        postInstallContext: LoaderPostInstallContext? = nil
    ) {
        self.childMetadata = childMetadata
        self.extraLibraries = extraLibraries
        self.postInstallContext = postInstallContext
    }

    public static let vanilla = LoaderPreparedInstallation()
}
