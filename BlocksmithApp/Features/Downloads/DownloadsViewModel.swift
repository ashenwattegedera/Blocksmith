import Foundation
import Observation
import BlocksmithApplication
import BlocksmithDomain

/// Filter options for the Downloads view.
enum DownloadFilter: String, CaseIterable, Sendable, Identifiable {
    case all
    case active
    case completed
    case failed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .active: "Active"
        case .completed: "Completed"
        case .failed: "Failed"
        }
    }
}

/// Presentation state and controls for `DownloadsView`.
@MainActor
@Observable
final class DownloadsViewModel {
    private(set) var items: [DownloadItem]
    private(set) var currentStage: InstallationStage?
    private(set) var activeInstanceName: String?
    private(set) var errorMessage: String?
    private(set) var isInstalling: Bool = false
    var filter: DownloadFilter = .all

    private let installationCoordinator: InstallationCoordinating?
    private var activeInstallTask: Task<Void, Never>?
    /// Identifies the current installation run. A run that was cancelled or replaced finishes
    /// asynchronously and must not touch the state of the run that superseded it.
    private var activeRunID: UUID?
    /// The instance of the most recent installation run, used to retry it.
    private var lastInstalledInstance: MinecraftInstance?

    init(
        items: [DownloadItem] = [],
        installationCoordinator: InstallationCoordinating? = nil
    ) {
        self.items = items
        self.installationCoordinator = installationCoordinator
    }

    var filteredItems: [DownloadItem] {
        switch filter {
        case .all:
            items
        case .active:
            items.filter { $0.status.isActive }
        case .completed:
            items.filter { $0.status == .completed }
        case .failed:
            items.filter { $0.status.isFailed }
        }
    }

    var activeCount: Int {
        items.filter { $0.status.isActive }.count
    }

    var completedCount: Int {
        items.filter { $0.status == .completed }.count
    }

    var failedCount: Int {
        items.filter { $0.status.isFailed }.count
    }

    var isInstallationComplete: Bool {
        !isInstalling
            && errorMessage == nil
            && failedCount == 0
            && activeCount == 0
            && !items.contains { $0.status == .cancelled }
            && ((!items.isEmpty && completedCount == items.count) || currentStage == .completed)
    }

    var overallProgress: Double {
        guard !items.isEmpty else { return 0 }
        let total = items.reduce(0.0) { $0 + $1.progress }
        return total / Double(items.count)
    }

    func enqueue(_ item: DownloadItem) {
        items.append(item)
    }

    /// `true` when a finished or failed installation can be started again.
    var canRetry: Bool {
        !isInstalling && installationCoordinator != nil && lastInstalledInstance != nil
    }

    /// Cancels the installation that the active item belongs to.
    ///
    /// Files of one instance are downloaded and verified as a single installation, so an
    /// individual file cannot be cancelled on its own; cancelling it stops the whole run.
    func cancelItem(id: UUID) {
        guard let item = items.first(where: { $0.id == id }),
              item.status.isActive,
              isInstalling else { return }
        cancelAll()
    }

    /// Restarts the installation that a failed or cancelled item belongs to.
    ///
    /// Already-downloaded files are verified against their checksums and reused from the cache,
    /// so only missing or invalid files are fetched again.
    func retryItem(id: UUID) {
        guard canRetry,
              let lastInstalledInstance,
              let item = items.first(where: { $0.id == id }) else { return }
        switch item.status {
        case .failed, .cancelled:
            startInstallation(for: lastInstalledInstance)
        case .queued, .downloading, .verifying, .completed:
            break
        }
    }

    func cancelAll() {
        activeInstallTask?.cancel()
        activeInstallTask = nil
        activeRunID = nil
        isInstalling = false
        for index in items.indices where items[index].status.isActive {
            items[index].status = .cancelled
        }
    }

    func clearCompleted() {
        items.removeAll { $0.status.isFinished }
        if items.isEmpty && !isInstalling {
            currentStage = nil
            activeInstanceName = nil
        }
    }

    /// Starts an asynchronous 7-stage installation/verification run for the given instance.
    func startInstallation(for instance: MinecraftInstance) {
        activeInstallTask?.cancel()
        activeInstallTask = nil

        guard let installationCoordinator else {
            errorMessage = "Installation coordinator is not configured."
            isInstalling = false
            return
        }

        items.removeAll()
        lastInstalledInstance = instance
        activeInstanceName = instance.name
        currentStage = .resolvingVersion
        errorMessage = nil
        isInstalling = true

        let runID = UUID()
        activeRunID = runID
        activeInstallTask = Task { [weak self] in
            do {
                for try await event in installationCoordinator.install(instance: instance) {
                    guard let self, !Task.isCancelled, activeRunID == runID else { break }
                    currentStage = event.stage
                    if let fileEvent = event.currentFileEvent {
                        applyBatchEvent(fileEvent)
                    }
                }
                self?.finishRun(runID, failure: nil)
            } catch is CancellationError {
                self?.finishRun(runID, failure: nil, wasCancelled: true)
            } catch DownloadError.cancelled {
                self?.finishRun(runID, failure: nil, wasCancelled: true)
            } catch {
                self?.finishRun(runID, failure: error)
            }
        }
    }

    /// Applies end-of-run state, ignoring runs that were cancelled or replaced in the meantime.
    private func finishRun(_ runID: UUID, failure: Error?, wasCancelled: Bool = false) {
        guard activeRunID == runID else { return }
        if let failure {
            errorMessage = failure.localizedDescription
        }
        if wasCancelled || failure != nil {
            markActiveItemsCancelled()
        }
        isInstalling = false
        activeInstallTask = nil
        activeRunID = nil
    }

    private func applyBatchEvent(_ event: DownloadBatchEvent) {
        let mappedStatus = mapStatus(event.state)
        let mappedSubtitle = switch event.state {
        case .completed(let wasCacheHit) where wasCacheHit:
            "\(event.subtitle) (cached)"
        default:
            event.subtitle
        }

        if let index = items.firstIndex(where: { $0.id == event.requestID }) {
            items[index].subtitle = mappedSubtitle
            items[index].bytesReceived = event.bytesReceived
            if let totalBytes = event.totalBytes {
                items[index].totalBytes = totalBytes
            }
            items[index].status = mappedStatus
        } else {
            items.append(
                DownloadItem(
                    id: event.requestID,
                    title: event.title,
                    subtitle: mappedSubtitle,
                    bytesReceived: event.bytesReceived,
                    totalBytes: event.totalBytes,
                    status: mappedStatus
                )
            )
        }
    }

    private func mapStatus(_ state: DownloadTransferState) -> DownloadItemStatus {
        switch state {
        case .queued:
            .queued
        case .downloading:
            .downloading
        case .verifying:
            .verifying
        case .completed:
            .completed
        case .failed(let message):
            .failed(message)
        case .cancelled:
            .cancelled
        }
    }

    private func markActiveItemsCancelled() {
        for index in items.indices where items[index].status.isActive {
            items[index].status = .cancelled
        }
    }
}
