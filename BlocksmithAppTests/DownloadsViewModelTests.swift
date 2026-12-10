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

        // Without a prior installation run there is nothing to retry, so the item is left untouched.
        XCTAssertFalse(viewModel.canRetry)
        viewModel.retryItem(id: failedItem.id)
        XCTAssertEqual(viewModel.items.first { $0.id == failedItem.id }?.status, .failed("Checksum mismatch"))

        viewModel.cancelAll()
        XCTAssertEqual(viewModel.activeCount, 0)

        // "Clear Finished" removes completed and cancelled items but keeps failures visible.
        viewModel.clearCompleted()
        XCTAssertEqual(viewModel.items.map(\.title), ["lwjgl.jar"])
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

    func testRetryItemRestartsTheFailedInstallation() async throws {
        let instance = MinecraftInstance(name: "Flaky 1.21.4", gameVersion: "1.21.4")
        let requestID = UUID()
        let attempts = InstallAttemptCounter()
        let coordinator = MockInstallationCoordinator { _, _, _ in
            let attempt = attempts.increment()
            return AsyncThrowingStream { continuation in
                let state: DownloadTransferState = attempt == 1 ? .failed("HTTP 503") : .completed(wasCacheHit: false)
                continuation.yield(
                    InstallationProgressEvent(
                        instanceID: instance.id,
                        stage: .downloadingArtifacts,
                        completedFiles: attempt == 1 ? 0 : 1,
                        totalFiles: 1,
                        currentFileEvent: DownloadBatchEvent(
                            requestID: requestID,
                            title: "1.21.4.jar",
                            subtitle: "Minecraft Client",
                            category: .client,
                            bytesReceived: 0,
                            totalBytes: 1024,
                            state: state,
                            completedCount: attempt == 1 ? 0 : 1,
                            totalCount: 1
                        )
                    )
                )
                if attempt == 1 {
                    continuation.finish(throwing: DownloadError.httpStatus(url: "https://example.test/client.jar", statusCode: 503))
                } else {
                    continuation.finish()
                }
            }
        }

        let viewModel = DownloadsViewModel(installationCoordinator: coordinator)
        viewModel.startInstallation(for: instance)
        await waitUntil { !viewModel.isInstalling }

        XCTAssertNotNil(viewModel.errorMessage)
        XCTAssertTrue(viewModel.items.first?.status.isFailed == true)
        XCTAssertTrue(viewModel.canRetry)

        viewModel.retryItem(id: requestID)
        await waitUntil { !viewModel.isInstalling && viewModel.items.first?.status == .completed }

        XCTAssertEqual(attempts.value, 2)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(viewModel.items.first?.status, .completed)
    }

    func testCancelItemCancelsTheWholeActiveInstallation() async throws {
        let instance = MinecraftInstance(name: "Long 1.21.4", gameVersion: "1.21.4")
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
                            bytesReceived: 10,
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
                continuation.onTermination = { _ in waitTask.cancel() }
            }
        }

        let viewModel = DownloadsViewModel(installationCoordinator: coordinator)
        viewModel.startInstallation(for: instance)
        await waitUntil { !viewModel.items.isEmpty }

        viewModel.cancelItem(id: requestID)

        XCTAssertFalse(viewModel.isInstalling)
        XCTAssertEqual(viewModel.items.first?.status, .cancelled)
        XCTAssertNil(viewModel.errorMessage)
    }

    func testReplacedInstallationDoesNotResetTheNewRunWhenItFinishesCancelling() async throws {
        let firstInstance = MinecraftInstance(name: "First 1.21.4", gameVersion: "1.21.4")
        let secondInstance = MinecraftInstance(name: "Second 1.20.1", gameVersion: "1.20.1")
        let secondRequestID = UUID()

        let coordinator = MockInstallationCoordinator { instance, _, _ in
            AsyncThrowingStream { continuation in
                let isSecond = instance.id == secondInstance.id
                continuation.yield(
                    InstallationProgressEvent(
                        instanceID: instance.id,
                        stage: .downloadingArtifacts,
                        completedFiles: 0,
                        totalFiles: 1,
                        currentFileEvent: DownloadBatchEvent(
                            requestID: isSecond ? secondRequestID : UUID(),
                            title: "\(instance.gameVersion).jar",
                            subtitle: "Minecraft Client",
                            category: .client,
                            bytesReceived: 10,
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
                    // The cancelled run finishes slightly later, after the new run started.
                    Task {
                        try? await Task.sleep(nanoseconds: 20_000_000)
                        continuation.finish(throwing: DownloadError.cancelled)
                    }
                }
            }
        }

        let viewModel = DownloadsViewModel(installationCoordinator: coordinator)
        viewModel.startInstallation(for: firstInstance)
        await waitUntil { !viewModel.items.isEmpty }

        viewModel.startInstallation(for: secondInstance)
        await waitUntil { viewModel.items.first?.id == secondRequestID }
        // Give the replaced run time to unwind.
        try await Task.sleep(nanoseconds: 150_000_000)

        XCTAssertTrue(viewModel.isInstalling)
        XCTAssertEqual(viewModel.activeInstanceName, "Second 1.20.1")
        XCTAssertEqual(viewModel.items.map(\.id), [secondRequestID])
        XCTAssertEqual(viewModel.items.first?.status, .downloading)
        XCTAssertNil(viewModel.errorMessage)

        viewModel.cancelAll()
    }

    func testCompletionStateAndClearCompletedResetsSummary() async {
        let instance = MinecraftInstance(name: "FO", gameVersion: "1.21.4")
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
                            title: "client.jar",
                            subtitle: "Minecraft Client",
                            category: .client,
                            bytesReceived: 128,
                            totalBytes: 256,
                            state: .downloading,
                            completedCount: 0,
                            totalCount: 1
                        )
                    )
                )
                continuation.yield(
                    InstallationProgressEvent(
                        instanceID: instance.id,
                        stage: .completed,
                        completedFiles: 1,
                        totalFiles: 1,
                        currentFileEvent: DownloadBatchEvent(
                            requestID: requestID,
                            title: "client.jar",
                            subtitle: "Minecraft Client",
                            category: .client,
                            bytesReceived: 256,
                            totalBytes: 256,
                            state: .completed(wasCacheHit: false),
                            completedCount: 1,
                            totalCount: 1
                        )
                    )
                )
                continuation.finish()
            }
        }

        let viewModel = DownloadsViewModel(installationCoordinator: coordinator)
        viewModel.startInstallation(for: instance)
        XCTAssertFalse(viewModel.isInstallationComplete)

        await waitUntil { !viewModel.isInstalling }
        XCTAssertTrue(viewModel.isInstallationComplete)
        XCTAssertEqual(viewModel.completedCount, 1)

        viewModel.clearCompleted()
        XCTAssertTrue(viewModel.items.isEmpty)
        XCTAssertNil(viewModel.currentStage)
        XCTAssertNil(viewModel.activeInstanceName)
        XCTAssertFalse(viewModel.isInstallationComplete)

        let failedViewModel = DownloadsViewModel(
            items: [
                DownloadItem(
                    title: "failed.jar",
                    subtitle: "Library",
                    bytesReceived: 0,
                    totalBytes: 100,
                    status: .failed("Checksum mismatch")
                )
            ]
        )
        XCTAssertFalse(failedViewModel.isInstallationComplete)

        let cancelledViewModel = DownloadsViewModel(
            items: [
                DownloadItem(
                    title: "cancelled.jar",
                    subtitle: "Library",
                    bytesReceived: 50,
                    totalBytes: 100,
                    status: .cancelled
                )
            ]
        )
        XCTAssertFalse(cancelledViewModel.isInstallationComplete)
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

private final class InstallAttemptCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int {
        lock.withLock { count }
    }

    func increment() -> Int {
        lock.withLock {
            count += 1
            return count
        }
    }
}
