import Foundation
import BlocksmithDomain

/// Coordinates validation and persistence of global launcher preferences.
public final class SettingsCoordinator: SettingsCoordinating, Sendable {
    private let repository: SettingsRepository
    private let logger: AppLogging

    public var storageRootURL: URL {
        repository.storageRootURL
    }

    /// Creates a `SettingsCoordinator`.
    public init(repository: SettingsRepository, logger: AppLogging) {
        self.repository = repository
        self.logger = logger
    }

    public func loadSettings() async throws -> LauncherSettings {
        try await repository.loadSettings()
    }

    public func saveSettings(_ settings: LauncherSettings) async throws {
        try settings.validate()
        try await repository.saveSettings(settings)
        logger.info("Saved global launcher settings", category: .storage)
    }
}
