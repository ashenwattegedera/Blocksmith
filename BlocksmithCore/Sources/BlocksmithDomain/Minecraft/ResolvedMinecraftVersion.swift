import Foundation

/// Fully resolved library or native dependency ready for installation and classpath assembly.
public struct ResolvedLibrary: Sendable, Equatable {
    public let coordinate: MavenCoordinate
    public let relativePath: String
    public let downloadURL: URL
    public let sha1: String?
    public let size: Int?
    public let isNative: Bool
    public let requiresExtraction: Bool
    public let extractExcludes: [String]
    public let isLocallyGenerated: Bool

    public init(
        coordinate: MavenCoordinate,
        relativePath: String,
        downloadURL: URL,
        sha1: String? = nil,
        size: Int? = nil,
        isNative: Bool = false,
        requiresExtraction: Bool = false,
        extractExcludes: [String] = [],
        isLocallyGenerated: Bool = false
    ) {
        self.coordinate = coordinate
        self.relativePath = relativePath
        self.downloadURL = downloadURL
        self.sha1 = sha1
        self.size = size
        self.isNative = isNative
        self.requiresExtraction = requiresExtraction
        self.extractExcludes = extractExcludes
        self.isLocallyGenerated = isLocallyGenerated
    }
}

/// Flattened, environment-evaluated Minecraft profile produced by merging an `inheritsFrom` chain.
public struct ResolvedMinecraftVersion: Sendable, Equatable, Identifiable {
    public let id: String
    public let inheritanceChain: [String]
    public let mainClass: String
    public let clientDownload: DownloadArtifact?
    public let assetIndex: AssetIndexReference?
    public let assetsID: String?
    public let requiredJavaMajorVersion: Int
    public let libraries: [ResolvedLibrary]
    public let jvmArguments: [ArgumentValue]
    public let gameArguments: [ArgumentValue]
    public let legacyMinecraftArguments: String?
    public let environment: EvaluationEnvironment

    /// Base Mojang Minecraft version ID at the root of `inheritanceChain`.
    public var baseGameVersionID: String {
        inheritanceChain.last ?? id
    }

    public init(
        id: String,
        inheritanceChain: [String],
        mainClass: String,
        clientDownload: DownloadArtifact?,
        assetIndex: AssetIndexReference?,
        assetsID: String?,
        requiredJavaMajorVersion: Int,
        libraries: [ResolvedLibrary],
        jvmArguments: [ArgumentValue],
        gameArguments: [ArgumentValue],
        legacyMinecraftArguments: String?,
        environment: EvaluationEnvironment
    ) {
        self.id = id
        self.inheritanceChain = inheritanceChain
        self.mainClass = mainClass
        self.clientDownload = clientDownload
        self.assetIndex = assetIndex
        self.assetsID = assetsID
        self.requiredJavaMajorVersion = requiredJavaMajorVersion
        self.libraries = libraries
        self.jvmArguments = jvmArguments
        self.gameArguments = gameArguments
        self.legacyMinecraftArguments = legacyMinecraftArguments
        self.environment = environment
    }
}
