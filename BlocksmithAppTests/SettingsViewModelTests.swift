import XCTest
@testable import Blocksmith
import BlocksmithDomain
import BlocksmithApplication

@MainActor
final class SettingsViewModelTests: XCTestCase {
    func testLoadSaveResetAndMemoryPresets() async {
        let coordinator = MockSettingsCoordinator(
            storageRootURL: URL(fileURLWithPath: "/tmp/blocksmith-settings-test", isDirectory: true)
        )
        let viewModel = SettingsViewModel(settingsCoordinator: coordinator)

        await viewModel.load()
        XCTAssertFalse(viewModel.hasUnsavedChanges)
        XCTAssertEqual(viewModel.storageRootPath, "/tmp/blocksmith-settings-test")

        viewModel.applyMemoryPreset(minimumMB: 1024, maximumMB: 8192)
        viewModel.defaultJavaPathText = " /Library/Java/temurin-21/bin/java "
        viewModel.settings.maxConcurrentDownloads = 12
        XCTAssertTrue(viewModel.hasUnsavedChanges)
        XCTAssertTrue(viewModel.memoryRangeIsValid)

        await viewModel.save()
        XCTAssertFalse(viewModel.hasUnsavedChanges)
        XCTAssertEqual(viewModel.statusMessage, "Settings saved.")
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(viewModel.settings.defaultJavaPath, "/Library/Java/temurin-21/bin/java")

        viewModel.settings.defaultMinimumMemoryMB = 16384
        viewModel.settings.defaultMaximumMemoryMB = 4096
        XCTAssertFalse(viewModel.memoryRangeIsValid)
        viewModel.resetChanges()
        XCTAssertTrue(viewModel.memoryRangeIsValid)
        XCTAssertFalse(viewModel.hasUnsavedChanges)
    }

    func testSaveInvalidSettingsSurfacesError() async {
        let coordinator = MockSettingsCoordinator(
            storageRootURL: URL(fileURLWithPath: "/tmp/blocksmith-settings-test", isDirectory: true)
        )
        let viewModel = SettingsViewModel(settingsCoordinator: coordinator)
        await viewModel.load()

        viewModel.settings.maxConcurrentDownloads = 50
        await viewModel.save()
        XCTAssertNotNil(viewModel.errorMessage)
        XCTAssertNil(viewModel.statusMessage)
    }

    func testSettingsTabDefaultsAndMetadata() {
        let coordinator = MockSettingsCoordinator(
            storageRootURL: URL(fileURLWithPath: "/tmp/blocksmith-settings-test", isDirectory: true)
        )
        let viewModel = SettingsViewModel(settingsCoordinator: coordinator)

        XCTAssertEqual(viewModel.selectedTab, .general)
        XCTAssertEqual(SettingsTab.allCases.count, 5)
        for tab in SettingsTab.allCases {
            XCTAssertFalse(tab.title.isEmpty)
            XCTAssertFalse(tab.systemImage.isEmpty)
        }
    }
}

actor MockSettingsCoordinator: SettingsCoordinating {
    nonisolated let storageRootURL: URL
    private var settings: LauncherSettings

    init(storageRootURL: URL, initial: LauncherSettings = .default) {
        self.storageRootURL = storageRootURL
        self.settings = initial
    }

    func loadSettings() async throws -> LauncherSettings {
        settings
    }

    func saveSettings(_ settings: LauncherSettings) async throws {
        try settings.validate()
        self.settings = settings
    }
}
