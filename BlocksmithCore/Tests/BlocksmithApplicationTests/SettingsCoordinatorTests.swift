import XCTest
@testable import BlocksmithApplication
@testable import BlocksmithDomain

final class SettingsCoordinatorTests: XCTestCase {
    func testLoadAndSaveSettings() async throws {
        let repo = InMemorySettingsRepository()
        let coordinator = SettingsCoordinator(repository: repo, logger: NoOpLogger())

        var settings = try await coordinator.loadSettings()
        XCTAssertEqual(settings, .default)

        settings.maxConcurrentDownloads = 12
        settings.showConsoleOnLaunch = true
        try await coordinator.saveSettings(settings)

        let reloaded = try await coordinator.loadSettings()
        XCTAssertEqual(reloaded.maxConcurrentDownloads, 12)
        XCTAssertTrue(reloaded.showConsoleOnLaunch)
    }

    func testSaveRejectsInvalidSettingsBeforePersisting() async throws {
        let repo = InMemorySettingsRepository()
        let coordinator = SettingsCoordinator(repository: repo, logger: NoOpLogger())

        var invalid = LauncherSettings.default
        invalid.maxConcurrentDownloads = 99

        do {
            try await coordinator.saveSettings(invalid)
            XCTFail("Expected invalidSettings error")
        } catch let error as StorageError {
            guard case .invalidSettings = error else {
                XCTFail("Unexpected StorageError: \(error)")
                return
            }
        }

        let current = try await coordinator.loadSettings()
        XCTAssertEqual(current, .default)
    }
}
