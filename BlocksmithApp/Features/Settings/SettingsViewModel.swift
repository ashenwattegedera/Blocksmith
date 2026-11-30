import Foundation
import Observation
import BlocksmithDomain
import BlocksmithApplication

/// Presentation state and persistence intents for macOS Settings.
@MainActor
@Observable
final class SettingsViewModel {
    var settings: LauncherSettings = .default
    let storageRootPath: String
    private(set) var isLoading = false
    private(set) var isSaving = false
    var statusMessage: String?
    var errorMessage: String?

    private let settingsCoordinator: SettingsCoordinating

    init(settingsCoordinator: SettingsCoordinating) {
        self.settingsCoordinator = settingsCoordinator
        self.storageRootPath = settingsCoordinator.storageRootURL.path
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            settings = try await settingsCoordinator.loadSettings()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await settingsCoordinator.saveSettings(settings)
            statusMessage = "Settings saved."
            errorMessage = nil
        } catch {
            statusMessage = nil
            errorMessage = error.localizedDescription
        }
    }
}
