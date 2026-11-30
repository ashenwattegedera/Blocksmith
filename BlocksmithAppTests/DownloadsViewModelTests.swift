import XCTest
@testable import Blocksmith

@MainActor
final class DownloadsViewModelTests: XCTestCase {
    func testOverallProgressFilteringCancelAndRetry() {
        let activeItem = DownloadItem(
            title: "client.jar",
            subtitle: "Minecraft 1.21.4",
            bytesReceived: 500,
            totalBytes: 1000,
            status: .downloading
        )
        let completedItem = DownloadItem(
            title: "guava.jar",
            subtitle: "Library",
            bytesReceived: 200,
            totalBytes: 200,
            status: .completed
        )
        let failedItem = DownloadItem(
            title: "lwjgl.jar",
            subtitle: "Native",
            bytesReceived: 100,
            totalBytes: 1000,
            status: .failed("Checksum mismatch")
        )

        let viewModel = DownloadsViewModel(items: [activeItem, completedItem, failedItem])

        XCTAssertEqual(viewModel.activeCount, 1)
        XCTAssertEqual(viewModel.failedCount, 1)
        XCTAssertEqual(viewModel.overallProgress, (0.5 + 1.0 + 0.1) / 3.0, accuracy: 0.001)

        viewModel.filter = .active
        XCTAssertEqual(viewModel.filteredItems.map(\.title), ["client.jar"])

        viewModel.filter = .failed
        XCTAssertEqual(viewModel.filteredItems.map(\.title), ["lwjgl.jar"])

        viewModel.retryItem(id: failedItem.id)
        XCTAssertEqual(viewModel.items.first { $0.id == failedItem.id }?.status, .queued)
        XCTAssertEqual(viewModel.items.first { $0.id == failedItem.id }?.bytesReceived, 0)

        viewModel.cancelAll()
        XCTAssertEqual(viewModel.activeCount, 0)

        viewModel.clearCompleted()
        XCTAssertTrue(viewModel.items.isEmpty)
    }
}
