import Foundation

/// Global launcher preferences persisted to `config/settings.json`.
public struct LauncherSettings: Codable, Sendable, Equatable {
    /// Current persisted `settings.json` schema version.
    public static let currentSchemaVersion = 1

    /// Default settings applied when no `settings.json` file exists yet.
    public static let `default` = LauncherSettings()

    /// Schema version for forward-compatibility and migrations.
    public let schemaVersion: Int

    /// Default `-Xms` allocation in megabytes for newly created instances.
    public var defaultMinimumMemoryMB: Int

    /// Default `-Xmx` allocation in megabytes for newly created instances.
    public var defaultMaximumMemoryMB: Int

    /// Optional global Java executable path override. `nil` enables metadata-driven auto-detection.
    public var defaultJavaPath: String?

    /// Maximum concurrent downloads permitted by the download engine (`1...16`).
    public var maxConcurrentDownloads: Int

    /// Optional custom storage root path overriding `~/Library/Application Support/Blocksmith/`.
    public var customStorageRootPath: String?

    /// Whether the main launcher window remains visible while Minecraft is running.
    public var keepLauncherOpenOnLaunch: Bool

    /// Whether launching an instance automatically opens or focuses the Console view.
    public var showConsoleOnLaunch: Bool

    /// Maximum number of archived log files retained per instance.
    public var retainedLogFilesPerInstance: Int

    /// Creates global launcher settings.
    public init(
        schemaVersion: Int = LauncherSettings.currentSchemaVersion,
        defaultMinimumMemoryMB: Int = MinecraftInstance.defaultMinimumMemoryMB,
        defaultMaximumMemoryMB: Int = MinecraftInstance.defaultMaximumMemoryMB,
        defaultJavaPath: String? = nil,
        maxConcurrentDownloads: Int = 8,
        customStorageRootPath: String? = nil,
        keepLauncherOpenOnLaunch: Bool = true,
        showConsoleOnLaunch: Bool = false,
        retainedLogFilesPerInstance: Int = 10
    ) {
        self.schemaVersion = schemaVersion
        self.defaultMinimumMemoryMB = defaultMinimumMemoryMB
        self.defaultMaximumMemoryMB = defaultMaximumMemoryMB
        self.defaultJavaPath = defaultJavaPath
        self.maxConcurrentDownloads = maxConcurrentDownloads
        self.customStorageRootPath = customStorageRootPath
        self.keepLauncherOpenOnLaunch = keepLauncherOpenOnLaunch
        self.showConsoleOnLaunch = showConsoleOnLaunch
        self.retainedLogFilesPerInstance = retainedLogFilesPerInstance
    }

    /// Validates settings invariants prior to persistence.
    public func validate() throws {
        guard schemaVersion >= 1, schemaVersion <= Self.currentSchemaVersion else {
            throw StorageError.unsupportedSchemaVersion(
                found: schemaVersion,
                supported: Self.currentSchemaVersion
            )
        }

        guard defaultMinimumMemoryMB >= 128, defaultMinimumMemoryMB <= defaultMaximumMemoryMB else {
            throw StorageError.invalidSettings(
                "Default minimum memory (\(defaultMinimumMemoryMB) MB) must be at least 128 MB and not exceed maximum (\(defaultMaximumMemoryMB) MB)."
            )
        }

        guard (1...16).contains(maxConcurrentDownloads) else {
            throw StorageError.invalidSettings(
                "Maximum concurrent downloads (\(maxConcurrentDownloads)) must be between 1 and 16."
            )
        }

        guard retainedLogFilesPerInstance >= 1 else {
            throw StorageError.invalidSettings(
                "Retained log files per instance must be at least 1."
            )
        }
    }
}
