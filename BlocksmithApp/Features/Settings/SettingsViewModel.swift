import Foundation
import Observation
import BlocksmithDomain
import BlocksmithApplication

/// Tab identifiers for the `SettingsView` sidebar.
enum SettingsTab: String, CaseIterable, Sendable, Identifiable {
    case general
    case minecraft
    case java
    case downloads
    case storage

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .minecraft: "Minecraft"
        case .java: "Java"
        case .downloads: "Downloads"
        case .storage: "Storage"
        }
    }

    var systemImage: String {
        switch self {
        case .general: "gearshape"
        case .minecraft: "cube"
        case .java: "cup.and.saucer"
        case .downloads: "arrow.down.circle"
        case .storage: "internaldrive"
        }
    }
}

/// Presentation state and persistence intents for macOS Settings.
@MainActor
@Observable
final class SettingsViewModel {
    private var originalSettings: LauncherSettings = .default
    var selectedTab: SettingsTab = .general
    var settings: LauncherSettings = .default
    var defaultJavaPathText = ""
    var customStorageRootPathText = ""
    let storageRootURL: URL
    private(set) var isLoading = false
    private(set) var isSaving = false
    private(set) var discoveredJavaRuntimes: [JavaRuntime] = []
    private(set) var isDetectingJava = false
    private(set) var javaDetectionNote: String?
    var statusMessage: String?
    var errorMessage: String?

    private let settingsCoordinator: SettingsCoordinating
    private let launchCoordinator: LaunchCoordinating?
    private let fileOpener: (any FileSystemOpening)?

    init(
        settingsCoordinator: SettingsCoordinating,
        launchCoordinator: LaunchCoordinating? = nil,
        fileOpener: (any FileSystemOpening)? = nil
    ) {
        self.settingsCoordinator = settingsCoordinator
        self.launchCoordinator = launchCoordinator
        self.fileOpener = fileOpener
        self.storageRootURL = settingsCoordinator.storageRootURL
    }

    func openStorageRoot() {
        do {
            try fileOpener?.openDirectory(at: storageRootURL)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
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

    func detectJavaRuntimes() async {
        guard let launchCoordinator else {
            javaDetectionNote = "Java detection is unavailable."
            return
        }
        isDetectingJava = true
        defer { isDetectingJava = false }
        do {
            let runtimes = try await launchCoordinator.discoverJavaRuntimes()
            discoveredJavaRuntimes = runtimes
            javaDetectionNote = runtimes.isEmpty
                ? "No registered system JDKs found via `/usr/libexec/java_home -V`."
                : "Found \(runtimes.count) installed Java runtime(s)."
        } catch {
            javaDetectionNote = error.localizedDescription
        }
    }

    private static func trimmedOrNil(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
