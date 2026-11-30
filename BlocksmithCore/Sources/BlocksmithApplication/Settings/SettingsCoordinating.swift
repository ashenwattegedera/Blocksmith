import Foundation
import BlocksmithDomain

/// Application-layer boundary for reading and updating global launcher settings.
public protocol SettingsCoordinating: Sendable {
    /// Root storage directory currently configured for Blocksmith.
    var storageRootURL: URL { get }

    /// Loads global launcher settings.
    func loadSettings() async throws -> LauncherSettings

    /// Validates and persists updated launcher settings.
    func saveSettings(_ settings: LauncherSettings) async throws
}
