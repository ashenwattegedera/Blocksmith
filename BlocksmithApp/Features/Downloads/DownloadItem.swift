import Foundation

/// Transfer lifecycle state shown in the Downloads screen.
enum DownloadItemStatus: Sendable, Equatable {
    case queued
    case downloading
    case verifying
    case completed
    case failed(String)
    case cancelled

    var isActive: Bool {
        switch self {
        case .queued, .downloading, .verifying:
            true
        case .completed, .failed, .cancelled:
            false
        }
    }

    var isFailed: Bool {
        if case .failed = self { return true }
        return false
    }

    var isFinished: Bool {
        switch self {
        case .completed, .cancelled:
            true
        case .queued, .downloading, .verifying, .failed:
            false
        }
    }

    var displayLabel: String {
        switch self {
        case .queued: "Queued"
        case .downloading: "Downloading"
        case .verifying: "Verifying SHA-1"
        case .completed: "Completed"
        case .failed(let message): "Failed: \(message)"
        case .cancelled: "Cancelled"
        }
    }
}

/// UI presentation model for a single download transfer row.
struct DownloadItem: Identifiable, Sendable, Equatable {
    let id: UUID
    let title: String
    var subtitle: String
    var bytesReceived: Int64
    var totalBytes: Int64?
    var status: DownloadItemStatus

    init(
        id: UUID = UUID(),
        title: String,
        subtitle: String,
        bytesReceived: Int64 = 0,
        totalBytes: Int64? = nil,
        status: DownloadItemStatus = .queued
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.bytesReceived = bytesReceived
        self.totalBytes = totalBytes
        self.status = status
    }

    var progress: Double {
        if case .completed = status {
            return 1.0
        }
        guard let totalBytes, totalBytes > 0 else {
            return 0.0
        }
        return min(max(Double(bytesReceived) / Double(totalBytes), 0.0), 1.0)
    }
}
