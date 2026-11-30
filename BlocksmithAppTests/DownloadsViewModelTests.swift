import XCTest
@testable import Blocksmith
import BlocksmithApplication
import BlocksmithDomain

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

    func testStartInstallationStreamsStagesAndFileEvents() async throws {
        let instance = MinecraftInstance(name: "Vanilla 1.21.4", gameVersion: "1.21.4")
        let requestID = UUID()
        let coordinator = MockInstallationCoordinator { _, _, _ in
            AsyncThrowingStream { continuation in
                continuation.yield(InstallationProgressEvent(instanceID: instance.id, stage: .resolvingVersion))
                continuation.yield(
                    InstallationProgressEvent(
                        instanceID: instance.id,
                        stage: .downloadingArtifacts,
                        completedFiles: 0,
                        totalFiles: 1,
                        currentFileEvent: DownloadBatchEvent(
                            requestID: requestID,
                            title: "1.21.4.jar",
                            subtitle: "Minecraft Client",
                            category: .client,
                            bytesReceived: 512,
                            totalBytes: 1024,
                            state: .downloading,
                            completedCount: 0,
                            totalCount: 1
                        )
                    )
                )
                continuation.yield(
                    InstallationProgressEvent(
                        instanceID: instance.id,
                        stage: .downloadingArtifacts,
                        completedFiles: 1,
                        totalFiles: 1,
                        currentFileEvent: DownloadBatchEvent(
                            requestID: requestID,
                            title: "1.21.4.jar",
                            subtitle: "Minecraft Client",
                            category: .client,
                            bytesReceived: 1024,
                            totalBytes: 1024,
                            state: .completed(wasCacheHit: true),
                            completedCount: 1,
                            totalCount: 1
                        )
                    )
                )
                continuation.yield(
                    InstallationProgressEvent(
                        instanceID: instance.id,
                        stage: .completed,
                        completedFiles: 1,
                        totalFiles: 1
                    )
                )
                continuation.finish()
            }
        }

        let viewModel = DownloadsViewModel(installationCoordinator: coordinator)
        viewModel.startInstallation(for: instance)

        await waitUntil { !viewModel.isInstalling }

        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(viewModel.activeInstanceName, "Vanilla 1.21.4")
        XCTAssertEqual(viewModel.currentStage, .completed)
        XCTAssertEqual(viewModel.items.count, 1)
        XCTAssertEqual(viewModel.items.first?.id, requestID)
        XCTAssertEqual(viewModel.items.first?.status, .completed)
        XCTAssertEqual(viewModel.items.first?.subtitle, "Minecraft Client (cached)")
    }

    func testCancelAllStopsActiveInstallationCleanlyWithoutErrorBanner() async throws {
        let instance = MinecraftInstance(name: "Cancelable 1.21.4", gameVersion: "1.21.4")
        let requestID = UUID()
        let coordinator = MockInstallationCoordinator { _, _, _ in
            AsyncThrowingStream { continuation in
                continuation.yield(
                    InstallationProgressEvent(
                        instanceID: instance.id,
                        stage: .downloadingArtifacts,
                        completedFiles: 0,
                        totalFiles: 1,
                        currentFileEvent: DownloadBatchEvent(
                            requestID: requestID,
                            title: "1.21.4.jar",
                            subtitle: "Minecraft Client",
                            category: .client,
                            bytesReceived: 100,
                            totalBytes: 1000,
                            state: .downloading,
                            completedCount: 0,
                            totalCount: 1
                        )
                    )
                )
                let waitTask = Task {
                    try await Task.sleep(nanoseconds: 5_000_000_000)
                    continuation.finish()
                }
                continuation.onTermination = { _ in
                    waitTask.cancel()
                    continuation.finish(throwing: DownloadError.cancelled)
                }
            }
        }

        let viewModel = DownloadsViewModel(installationCoordinator: coordinator)
        viewModel.startInstallation(for: instance)

        await waitUntil { !viewModel.items.isEmpty }
        viewModel.cancelAll()
        await waitUntil { !viewModel.isInstalling }

        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(viewModel.items.first?.status, .cancelled)
    }

    func testInstallationFailureSetsErrorMessage() async throws {
        let instance = MinecraftInstance(name: "Broken 1.21.4", gameVersion: "1.21.4")
        let coordinator = MockInstallationCoordinator { _, _, _ in
            AsyncThrowingStream { continuation in
                continuation.finish(
                    throwing: DownloadError.httpStatus(
                        url: "https://example.test/client.jar",
                        statusCode: 404
                    )
                )
            }
        }

        let viewModel = DownloadsViewModel(installationCoordinator: coordinator)
        viewModel.startInstallation(for: instance)

        await waitUntil { !viewModel.isInstalling }

        XCTAssertNotNil(viewModel.errorMessage)
    }

    private func waitUntil(condition: @MainActor () -> Bool) async {
        for _ in 0..<200 {
            if condition() {
                return
            }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }
}

private struct MockInstallationCoordinator: InstallationCoordinating {
    let streamBuilder: @Sendable (
        MinecraftInstance,
        EvaluationEnvironment,
        Bool
    ) -> AsyncThrowingStream<InstallationProgressEvent, Error>

    func install(
        instance: MinecraftInstance,
        in environment: EvaluationEnvironment,
        forceRefreshMetadata: Bool
    ) -> AsyncThrowingStream<InstallationProgressEvent, Error> {
        streamBuilder(instance, environment, forceRefreshMetadata)
    }

    func installAndWait(
        instance: MinecraftInstance,
        in environment: EvaluationEnvironment,
        forceRefreshMetadata: Bool
    ) async throws -> ResolvedMinecraftVersion {
        throw MinecraftError.versionNotFound(instance.gameVersion)
    }

    func performStartupMaintenance() async -> Int {
        0
    }
}
