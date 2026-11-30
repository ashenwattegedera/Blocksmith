import Foundation

/// Portable manifest written inside exported `.blocksmith.zip` instance archives.
public struct BlocksmithArchiveManifest: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1
    public static let formatIdentifier = "blocksmith-instance"
    public static let manifestFileName = "blocksmith-instance.json"

    public let schemaVersion: Int
    public let format: String
    public let exportedAt: Date
    public let instance: MinecraftInstance

    public init(
        schemaVersion: Int = BlocksmithArchiveManifest.currentSchemaVersion,
        format: String = BlocksmithArchiveManifest.formatIdentifier,
        exportedAt: Date = Date(),
        instance: MinecraftInstance
    ) {
        self.schemaVersion = schemaVersion
        self.format = format
        self.exportedAt = exportedAt
        self.instance = instance
    }
}

/// Controls which isolated per-instance directories are included when exporting an archive.
public struct InstanceExportOptions: Sendable, Equatable {
    public var includeSaves: Bool
    public var includeMods: Bool
    public var includeConfig: Bool
    public var includeResourcePacks: Bool
    public var includeShaderPacks: Bool
    public var includeLogs: Bool

    public init(
        includeSaves: Bool = true,
        includeMods: Bool = true,
        includeConfig: Bool = true,
        includeResourcePacks: Bool = true,
        includeShaderPacks: Bool = true,
        includeLogs: Bool = false
    ) {
        self.includeSaves = includeSaves
        self.includeMods = includeMods
        self.includeConfig = includeConfig
        self.includeResourcePacks = includeResourcePacks
        self.includeShaderPacks = includeShaderPacks
        self.includeLogs = includeLogs
    }
}
