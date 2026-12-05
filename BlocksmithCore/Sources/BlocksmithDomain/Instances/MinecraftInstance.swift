import Foundation

/// Represents an independent Minecraft installation managed by Blocksmith.
///
/// Gameplay files (`mods/`, `saves/`, `config/`, `resourcepacks/`, `shaderpacks/`)
/// live under the instance's `relativeGameDirectory`, while immutable assets, libraries,
/// and version manifests are shared globally.
public struct MinecraftInstance: Codable, Identifiable, Sendable, Equatable {
    /// Current persisted `instance.json` schema version.
    public static let currentSchemaVersion = 1

    /// Default minimum JVM heap allocation in megabytes.
    public static let defaultMinimumMemoryMB = 512

    /// Default maximum JVM heap allocation in megabytes.
    public static let defaultMaximumMemoryMB = 4096

    /// Default game directory path relative to the instance folder.
    public static let defaultRelativeGameDirectory = "minecraft"

    /// Schema version for forward-compatibility and migrations.
    public let schemaVersion: Int

    /// Unique stable identifier for the instance.
    public let id: UUID

    /// User-visible name of the instance.
    public var name: String

    /// Target Minecraft version identifier (for example, `"1.21.4"`).
    public var gameVersion: String

    /// Optional mod loader configuration. `nil` or `.vanilla` indicates unmodded Vanilla.
    public var loader: LoaderConfiguration?

    /// Optional per-instance Java executable override.
    public var javaPath: URL?

    /// Minimum JVM heap memory (`-Xms`) in megabytes.
    public var minimumMemoryMB: Int

    /// Maximum JVM heap memory (`-Xmx`) in megabytes.
    public var maximumMemoryMB: Int

    /// Additional user-supplied JVM flags.
    public var jvmArguments: [String]

    /// Additional user-supplied Minecraft game arguments.
    public var gameArguments: [String]

    /// Path to the game working directory relative to the instance folder.
    public var relativeGameDirectory: String

    /// Optional SF Symbol name or custom icon identifier.
    public var iconName: String?

    /// Optional modpack provenance and managed file tracking metadata.
    public var modpack: ModpackMetadata?

    /// Timestamp when the instance was created.
    public let createdAt: Date

    /// Timestamp of the most recent launch, if any.
    public var lastPlayedAt: Date?

    /// Creates a new `MinecraftInstance`.
    public init(
        schemaVersion: Int = MinecraftInstance.currentSchemaVersion,
        id: UUID = UUID(),
        name: String,
        gameVersion: String,
        loader: LoaderConfiguration? = nil,
        javaPath: URL? = nil,
        minimumMemoryMB: Int = MinecraftInstance.defaultMinimumMemoryMB,
        maximumMemoryMB: Int = MinecraftInstance.defaultMaximumMemoryMB,
        jvmArguments: [String] = [],
        gameArguments: [String] = [],
        relativeGameDirectory: String = MinecraftInstance.defaultRelativeGameDirectory,
        iconName: String? = nil,
        modpack: ModpackMetadata? = nil,
        createdAt: Date = Date(),
        lastPlayedAt: Date? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.name = name
        self.gameVersion = gameVersion
        self.loader = loader
        self.javaPath = javaPath
        self.minimumMemoryMB = minimumMemoryMB
        self.maximumMemoryMB = maximumMemoryMB
        self.jvmArguments = jvmArguments
        self.gameArguments = gameArguments
        self.relativeGameDirectory = relativeGameDirectory
        self.iconName = iconName
        self.modpack = modpack
        self.createdAt = createdAt
        self.lastPlayedAt = lastPlayedAt
    }

    /// Whether this instance uses a non-vanilla mod loader.
    public var isModded: Bool {
        loader?.isModded == true
    }

    /// Whether this instance was imported or installed as a modpack.
    public var isModpack: Bool {
        modpack != nil
    }

    /// Validates instance invariants prior to persistence or launch.
    public func validate() throws {
        guard schemaVersion >= 1, schemaVersion <= Self.currentSchemaVersion else {
            throw StorageError.unsupportedSchemaVersion(
                found: schemaVersion,
                supported: Self.currentSchemaVersion
            )
        }

        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw InstanceError.emptyName
        }

        if gameVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw InstanceError.emptyGameVersion
        }

        guard minimumMemoryMB >= 128, minimumMemoryMB <= maximumMemoryMB else {
            throw InstanceError.invalidMemoryRange(
                minimumMB: minimumMemoryMB,
                maximumMB: maximumMemoryMB
            )
        }

        try validateRelativeGameDirectory(relativeGameDirectory)
    }

    private func validateRelativeGameDirectory(_ path: String) throws {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.hasPrefix("/"),
              !trimmed.hasPrefix("~") else {
            throw InstanceError.invalidRelativeGameDirectory(path)
        }

        let components = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        guard !components.contains(where: { $0 == ".." || $0 == "." || $0.isEmpty }) else {
            throw InstanceError.invalidRelativeGameDirectory(path)
        }
    }
}
