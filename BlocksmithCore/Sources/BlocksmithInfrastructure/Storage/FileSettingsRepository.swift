import Foundation
import BlocksmithDomain

/// Filesystem-backed `SettingsRepository` persisting `config/settings.json` atomically.
public actor FileSettingsRepository: SettingsRepository {
    private let paths: StoragePaths
    private let store = AtomicJSONFileStore()

    nonisolated public var storageRootURL: URL {
        paths.rootURL
    }

    /// Creates a settings repository backed by `paths`.
    public init(paths: StoragePaths) {
        self.paths = paths
    }

    public func loadSettings() async throws -> LauncherSettings {
        let settingsURL = paths.settingsFileURL
        guard FileManager.default.fileExists(atPath: settingsURL.path) else {
            return LauncherSettings.default
        }

        return try store.read(
            LauncherSettings.self,
            from: settingsURL,
            maxSchemaVersion: LauncherSettings.currentSchemaVersion
        )
    }

    public func saveSettings(_ settings: LauncherSettings) async throws {
        try settings.validate()
        try store.write(settings, to: paths.settingsFileURL)
    }
}
