import XCTest
@testable import Blocksmith

@MainActor
final class ConsoleViewModelTests: XCTestCase {
    func testFilterSearchExportAndClear() {
        let fixedDate = Date(timeIntervalSince1970: 1_796_034_600)
        let debugEntry = ConsoleLogEntry(timestamp: fixedDate, level: .debug, source: "JVM", message: "Classloading started")
        let infoEntry = ConsoleLogEntry(timestamp: fixedDate, level: .info, source: "Minecraft", message: "Sound engine initialized")
        let errorEntry = ConsoleLogEntry(timestamp: fixedDate, level: .error, source: "Main", message: "Missing texture atlas")

        let viewModel = ConsoleViewModel(entries: [debugEntry, infoEntry])
        viewModel.append(errorEntry)

        XCTAssertEqual(viewModel.filteredEntries.count, 3)

        viewModel.minimumLevel = .warning
        XCTAssertEqual(viewModel.filteredEntries.map(\.source), ["Main"])

        viewModel.minimumLevel = .debug
        viewModel.searchText = "sound"
        XCTAssertEqual(viewModel.filteredEntries.map(\.source), ["Minecraft"])
        XCTAssertTrue(viewModel.formattedExportText.contains("[INFO] [Minecraft] Sound engine initialized"))

        viewModel.clear()
        XCTAssertTrue(viewModel.entries.isEmpty)
        XCTAssertTrue(viewModel.formattedExportText.isEmpty)
    }
}
