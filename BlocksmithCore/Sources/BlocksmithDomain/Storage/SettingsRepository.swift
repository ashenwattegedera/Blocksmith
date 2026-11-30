import Foundation

/// Persistence abstraction for global launcher settings.
public protocol SettingsRepository: Sendable {
    /// The resolved root directory used by Blocksmith for configuration and data.
    var storageRootURL: URL { get }

    /// Loads global launcher settings, returning defaults if none have been saved yet.
    func loadSettings() async throws -> LauncherSettings

    /// Validates and persists global launcher settings.
    func saveSettings(_ settings: LauncherSettings) async throws
}
