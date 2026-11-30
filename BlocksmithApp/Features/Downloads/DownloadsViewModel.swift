import Foundation
import Observation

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
///
/// Bound to real `DownloadEngine` events in Milestone 4.
@MainActor
@Observable
final class DownloadsViewModel {
    private(set) var items: [DownloadItem]
    var filter: DownloadFilter = .all

    init(items: [DownloadItem] = []) {
        self.items = items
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

    var failedCount: Int {
        items.filter { $0.status.isFailed }.count
    }

    var overallProgress: Double {
        guard !items.isEmpty else { return 0 }
        let total = items.reduce(0.0) { $0 + $1.progress }
        return total / Double(items.count)
    }

    func enqueue(_ item: DownloadItem) {
        items.append(item)
    }

    func cancelItem(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }),
              items[index].status.isActive else { return }
        items[index].status = .cancelled
    }

    func retryItem(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        switch items[index].status {
        case .failed, .cancelled:
            items[index].bytesReceived = 0
            items[index].status = .queued
        case .queued, .downloading, .verifying, .completed:
            break
        }
    }

    func cancelAll() {
        for index in items.indices where items[index].status.isActive {
            items[index].status = .cancelled
        }
    }

    func clearCompleted() {
        items.removeAll { $0.status.isFinished }
    }
}
