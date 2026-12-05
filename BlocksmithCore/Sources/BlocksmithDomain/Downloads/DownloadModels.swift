import Foundation

/// Artifact classification for download reporting and UI grouping.
public enum DownloadArtifactCategory: String, Codable, Sendable, Equatable, CaseIterable {
    case client
    case library
    case native
    case asset
    case metadata
    case mod
    case resourcePack
    case shaderPack
    case modpack
}

/// Request describing a single file to download, verify, and cache atomically.
public struct DownloadRequest: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let title: String
    public let subtitle: String
    public let category: DownloadArtifactCategory
    public let url: URL
    public let destinationURL: URL
    public let expectedSHA1: String?
    public let expectedSHA512: String?
    public let expectedSize: Int?

    public init(
        id: UUID = UUID(),
        title: String,
        subtitle: String,
        category: DownloadArtifactCategory,
        url: URL,
        destinationURL: URL,
        expectedSHA1: String? = nil,
        expectedSHA512: String? = nil,
        expectedSize: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.category = category
        self.url = url
        self.destinationURL = destinationURL
        self.expectedSHA1 = expectedSHA1?.lowercased()
        self.expectedSHA512 = expectedSHA512?.lowercased()
        self.expectedSize = expectedSize
    }
}

/// Result of a completed, verified download (or cache short-circuit).
public struct DownloadResult: Sendable, Equatable {
    public let request: DownloadRequest
    public let destinationURL: URL
    public let bytesWritten: Int64
    public let sha1: String
    public let wasCacheHit: Bool

    public init(
        request: DownloadRequest,
        destinationURL: URL,
        bytesWritten: Int64,
        sha1: String,
        wasCacheHit: Bool
    ) {
        self.request = request
        self.destinationURL = destinationURL
        self.bytesWritten = bytesWritten
        self.sha1 = sha1
        self.wasCacheHit = wasCacheHit
    }
}

/// Live transfer state emitted inside `DownloadBatchEvent`.
public enum DownloadTransferState: Sendable, Equatable {
    case queued
    case downloading
    case verifying
    case completed(wasCacheHit: Bool)
    case failed(String)
    case cancelled
}

/// Progress update for a single file inside a concurrent download batch.
public struct DownloadBatchEvent: Sendable, Equatable {
    public let requestID: UUID
    public let title: String
    public let subtitle: String
    public let category: DownloadArtifactCategory
    public let bytesReceived: Int64
    public let totalBytes: Int64?
    public let state: DownloadTransferState
    public let completedCount: Int
    public let totalCount: Int

    public init(
        requestID: UUID,
        title: String,
        subtitle: String,
        category: DownloadArtifactCategory,
        bytesReceived: Int64,
        totalBytes: Int64?,
        state: DownloadTransferState,
        completedCount: Int,
        totalCount: Int
    ) {
        self.requestID = requestID
        self.title = title
        self.subtitle = subtitle
        self.category = category
        self.bytesReceived = bytesReceived
        self.totalBytes = totalBytes
        self.state = state
        self.completedCount = completedCount
        self.totalCount = totalCount
    }
}
