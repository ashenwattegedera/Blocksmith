import Foundation

/// Domain errors raised during concurrent artifact downloading and verification.
public enum DownloadError: Error, Sendable, Equatable, LocalizedError {
    /// Server returned a non-2xx HTTP status code.
    case httpStatus(url: String, statusCode: Int)

    /// Network transport failed across all permitted retries.
    case networkFailure(url: String, reason: String)

    /// Downloaded file SHA-1 digest did not match metadata.
    case checksumMismatch(url: String, expected: String, actual: String)

    /// Downloaded file byte length did not match metadata.
    case sizeMismatch(url: String, expected: Int, actual: Int)

    /// Local filesystem temporary write or atomic commit failed.
    case fileSystemFailure(path: String, reason: String)

    /// Download or batch operation was cancelled.
    case cancelled

    /// Requested download concurrency is outside the allowed bounds.
    case invalidConcurrency(Int)

    public var errorDescription: String? {
        switch self {
        case .httpStatus(let url, let statusCode):
            "HTTP \(statusCode) while downloading \(url)."
        case .networkFailure(let url, let reason):
            "Download failed for \(url): \(reason)"
        case .checksumMismatch(let url, let expected, let actual):
            "SHA-1 mismatch for \(url) (expected \(expected), got \(actual))."
        case .sizeMismatch(let url, let expected, let actual):
            "Size mismatch for \(url) (expected \(expected) bytes, got \(actual) bytes)."
        case .fileSystemFailure(let path, let reason):
            "Filesystem failure writing \(path): \(reason)"
        case .cancelled:
            "Download was cancelled."
        case .invalidConcurrency(let value):
            "Invalid download concurrency \(value). Must be at least 1."
        }
    }
}
