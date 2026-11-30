import XCTest
@testable import BlocksmithDomain

final class LauncherSettingsTests: XCTestCase {
    func testDefaultSettingsAreValidAndRoundTrip() throws {
        let defaults = LauncherSettings.default
        try defaults.validate()

        let encoder = JSONEncoder()
        let data = try encoder.encode(defaults)
        let decoded = try JSONDecoder().decode(LauncherSettings.self, from: data)
        XCTAssertEqual(decoded, defaults)
        XCTAssertEqual(decoded.schemaVersion, LauncherSettings.currentSchemaVersion)
    }

    func testValidationRejectsInvalidConcurrencyAndMemory() {
        var lowConcurrency = LauncherSettings.default
        lowConcurrency.maxConcurrentDownloads = 0
        XCTAssertThrowsError(try lowConcurrency.validate())

        var highConcurrency = LauncherSettings.default
        highConcurrency.maxConcurrentDownloads = 32
        XCTAssertThrowsError(try highConcurrency.validate())

        var invalidMemory = LauncherSettings.default
        invalidMemory.defaultMinimumMemoryMB = 8192
        invalidMemory.defaultMaximumMemoryMB = 4096
        XCTAssertThrowsError(try invalidMemory.validate())

        var zeroLogs = LauncherSettings.default
        zeroLogs.retainedLogFilesPerInstance = 0
        XCTAssertThrowsError(try zeroLogs.validate())
    }

    func testValidationRejectsFutureSchemaVersion() {
        let future = LauncherSettings(schemaVersion: 42)
        XCTAssertThrowsError(try future.validate()) { error in
            XCTAssertEqual(
                error as? StorageError,
                .unsupportedSchemaVersion(found: 42, supported: LauncherSettings.currentSchemaVersion)
            )
        }
    }
}
