import Foundation
import Observation
import BlocksmithDomain
import BlocksmithApplication

/// Presentation state and persistence intents for macOS Settings.
@MainActor
@Observable
final class SettingsViewModel {
    private var originalSettings: LauncherSettings = .default
    var settings: LauncherSettings = .default
    var defaultJavaPathText = ""
    var customStorageRootPathText = ""
    let storageRootURL: URL
    private(set) var isLoading = false
    private(set) var isSaving = false
    var statusMessage: String?
    var errorMessage: String?

    private let settingsCoordinator: SettingsCoordinating

    init(settingsCoordinator: SettingsCoordinating) {
        self.settingsCoordinator = settingsCoordinator
        self.storageRootURL = settingsCoordinator.storageRootURL
    }

    var storageRootPath: String {
        storageRootURL.path
    }

    var memoryRangeIsValid: Bool {
        settings.defaultMinimumMemoryMB >= 128 && settings.defaultMinimumMemoryMB <= settings.defaultMaximumMemoryMB
    }

    var currentDraftSettings: LauncherSettings {
        var draft = settings
        draft.defaultJavaPath = Self.trimmedOrNil(defaultJavaPathText)
        draft.customStorageRootPath = Self.trimmedOrNil(customStorageRootPathText)
        return draft
    }

    var hasUnsavedChanges: Bool {
        currentDraftSettings != originalSettings
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let loaded = try await settingsCoordinator.loadSettings()
            originalSettings = loaded
            settings = loaded
            defaultJavaPathText = loaded.defaultJavaPath ?? ""
            customStorageRootPathText = loaded.customStorageRootPath ?? ""
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            let draft = currentDraftSettings
            try await settingsCoordinator.saveSettings(draft)
            originalSettings = draft
            settings = draft
            defaultJavaPathText = draft.defaultJavaPath ?? ""
            customStorageRootPathText = draft.customStorageRootPath ?? ""
            statusMessage = "Settings saved."
            errorMessage = nil
        } catch {
            statusMessage = nil
            errorMessage = error.localizedDescription
        }
    }

    func resetChanges() {
        settings = originalSettings
        defaultJavaPathText = originalSettings.defaultJavaPath ?? ""
        customStorageRootPathText = originalSettings.customStorageRootPath ?? ""
        statusMessage = nil
        errorMessage = nil
    }

    func applyMemoryPreset(minimumMB: Int, maximumMB: Int) {
        settings.defaultMinimumMemoryMB = minimumMB
        settings.defaultMaximumMemoryMB = maximumMB
        statusMessage = nil
    }

    private static func trimmedOrNil(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
