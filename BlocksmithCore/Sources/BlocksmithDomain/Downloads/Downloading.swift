import Foundation

/// Concurrent, SHA-1 verified artifact download service abstraction.
public protocol Downloading: Sendable {
    /// Downloads (or short-circuits from verified cache) a single artifact atomically.
    func download(_ request: DownloadRequest) async throws -> DownloadResult

    /// Downloads a batch of artifacts with bounded concurrency, emitting progress events.
    func downloadBatch(
        _ requests: [DownloadRequest],
        maxConcurrent: Int
    ) -> AsyncThrowingStream<DownloadBatchEvent, Error>
}
