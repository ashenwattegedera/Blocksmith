import Foundation

/// Persisted snapshot committed to `instances/<id>/metadata/resolved_version.json` when installation succeeds.
public struct ResolvedMinecraftVersionSnapshot: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let versionID: String
    public let inheritanceChain: [String]
    public let mainClass: String
    public let assetsID: String?
    public let requiredJavaMajorVersion: Int
    public let clientJARRelativePath: String?
    public let libraryRelativePaths: [String]
    public let nativeRelativePaths: [String]
    public let installedAt: Date

    public init(
        schemaVersion: Int = ResolvedMinecraftVersionSnapshot.currentSchemaVersion,
        versionID: String,
        inheritanceChain: [String],
        mainClass: String,
        assetsID: String?,
        requiredJavaMajorVersion: Int,
        clientJARRelativePath: String?,
        libraryRelativePaths: [String],
        nativeRelativePaths: [String],
        installedAt: Date = Date()
    ) {
        self.schemaVersion = schemaVersion
        self.versionID = versionID
        self.inheritanceChain = inheritanceChain
        self.mainClass = mainClass
        self.assetsID = assetsID
        self.requiredJavaMajorVersion = requiredJavaMajorVersion
        self.clientJARRelativePath = clientJARRelativePath
        self.libraryRelativePaths = libraryRelativePaths
        self.nativeRelativePaths = nativeRelativePaths
        self.installedAt = installedAt
    }

    public init(from resolved: ResolvedMinecraftVersion, installedAt: Date = Date()) {
        self.init(
            versionID: resolved.id,
            inheritanceChain: resolved.inheritanceChain,
            mainClass: resolved.mainClass,
            assetsID: resolved.assetsID,
            requiredJavaMajorVersion: resolved.requiredJavaMajorVersion,
            clientJARRelativePath: resolved.clientDownload != nil ? "\(resolved.baseGameVersionID)/\(resolved.baseGameVersionID).jar" : nil,
            libraryRelativePaths: resolved.libraries.filter { !$0.isNative }.map(\.relativePath),
            nativeRelativePaths: resolved.libraries.filter(\.isNative).map(\.relativePath),
            installedAt: installedAt
        )
    }
}
