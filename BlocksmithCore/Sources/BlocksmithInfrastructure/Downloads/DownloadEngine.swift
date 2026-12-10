import Foundation
import BlocksmithDomain

/// Actor-isolated concurrent download engine backed by `HTTPClient` with SHA-1 verification,
/// bounded concurrency, exponential backoff retries, cache short-circuiting, and atomic commits.
public actor DownloadEngine: Downloading {
    /// A shared transfer for one destination file and the callers currently awaiting it.
    ///
    /// The transfer task delivers its result to every registered waiter and removes the entry
    /// itself, on the actor, the moment it finishes. A finished (and especially a failed)
    /// transfer can therefore never be picked up by a later request for the same destination.
    private struct InFlightEntry {
        let id: UUID
        let task: Task<Void, Never>
        var waiters: [UUID: CheckedContinuation<DownloadResult, Error>]
    }

    private let httpClient: HTTPClient
    private let paths: StoragePaths
    private let logger: AppLogging
    private let maxTransientRetries: Int
    private let maxChecksumRetries: Int
    private let baseRetryDelayNanoseconds: UInt64

    private var inFlightEntries: [URL: InFlightEntry] = [:]

    public init(
        httpClient: HTTPClient,
        paths: StoragePaths,
        logger: AppLogging,
        maxTransientRetries: Int = 3,
        maxChecksumRetries: Int = 1,
        baseRetryDelayNanoseconds: UInt64 = 250_000_000
    ) {
        self.httpClient = httpClient
        self.paths = paths
        self.logger = logger
        self.maxTransientRetries = maxTransientRetries
        self.maxChecksumRetries = maxChecksumRetries
        self.baseRetryDelayNanoseconds = baseRetryDelayNanoseconds
    }

    public func download(_ request: DownloadRequest) async throws -> DownloadResult {
        try await download(request, progressHandler: nil)
    }

    nonisolated public func downloadBatch(
        _ requests: [DownloadRequest],
        maxConcurrent: Int
    ) -> AsyncThrowingStream<DownloadBatchEvent, Error> {
        AsyncThrowingStream { continuation in
            guard maxConcurrent >= 1 else {
                continuation.finish(throwing: DownloadError.invalidConcurrency(maxConcurrent))
                return
            }

            let deduplicated = Self.deduplicateRequests(requests)
            if deduplicated.isEmpty {
                continuation.finish()
                return
            }

            let driverTask = Task { [weak self] in
                guard let self else {
                    continuation.finish(throwing: DownloadError.cancelled)
                    return
                }

                let totalCount = deduplicated.count
                var completedCount = 0

                do {
                    try await withThrowingTaskGroup(of: DownloadResult.self) { group in
                        var nextIndex = 0

                        func enqueueNext() {
                            guard nextIndex < deduplicated.count else { return }
                            let request = deduplicated[nextIndex]
                            nextIndex += 1

                            let currentCompleted = completedCount
                            continuation.yield(
                                DownloadBatchEvent(
                                    requestID: request.id,
                                    title: request.title,
                                    subtitle: request.subtitle,
                                    category: request.category,
                                    bytesReceived: 0,
                                    totalBytes: request.expectedSize.map(Int64.init),
                                    state: .queued,
                                    completedCount: currentCompleted,
                                    totalCount: totalCount
                                )
                            )

                            group.addTask {
                                try await self.download(request) { state, bytesReceived, totalBytes in
                                    continuation.yield(
                                        DownloadBatchEvent(
                                            requestID: request.id,
                                            title: request.title,
                                            subtitle: request.subtitle,
                                            category: request.category,
                                            bytesReceived: bytesReceived,
                                            totalBytes: totalBytes,
                                            state: state,
                                            completedCount: currentCompleted,
                                            totalCount: totalCount
                                        )
                                    )
                                }
                            }
                        }

                        let initialBatchCount = min(maxConcurrent, deduplicated.count)
                        for _ in 0..<initialBatchCount {
                            enqueueNext()
                        }

                        while let result = try await group.next() {
                            try Task.checkCancellation()
                            completedCount += 1
                            continuation.yield(
                                DownloadBatchEvent(
                                    requestID: result.request.id,
                                    title: result.request.title,
                                    subtitle: result.request.subtitle,
                                    category: result.request.category,
                                    bytesReceived: result.bytesWritten,
                                    totalBytes: result.bytesWritten,
                                    state: .completed(wasCacheHit: result.wasCacheHit),
                                    completedCount: completedCount,
                                    totalCount: totalCount
                                )
                            )
                            enqueueNext()
                        }
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish(throwing: DownloadError.cancelled)
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                driverTask.cancel()
            }
        }
    }

    private func download(
        _ request: DownloadRequest,
        progressHandler: (@Sendable (DownloadTransferState, Int64, Int64?) -> Void)?
    ) async throws -> DownloadResult {
        try Task.checkCancellation()

        if let cached = cachedResultIfValid(for: request) {
            return cached
        }

        let key = request.destinationURL.standardizedFileURL
        let waiterID = UUID()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                // Cancellation that happened before this waiter registered is observed here;
                // later cancellation is handled by `cancelWaiter`.
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                registerWaiter(
                    waiterID,
                    continuation: continuation,
                    key: key,
                    request: request,
                    progressHandler: progressHandler
                )
            }
        } onCancel: {
            Task {
                await self.cancelWaiter(waiterID, key: key)
            }
        }
    }

    /// Attaches a waiter to the in-flight transfer for `key`, starting one if none exists.
    private func registerWaiter(
        _ waiterID: UUID,
        continuation: CheckedContinuation<DownloadResult, Error>,
        key: URL,
        request: DownloadRequest,
        progressHandler: (@Sendable (DownloadTransferState, Int64, Int64?) -> Void)?
    ) {
        if var existing = inFlightEntries[key] {
            existing.waiters[waiterID] = continuation
            inFlightEntries[key] = existing
            return
        }

        let entryID = UUID()
        let task = Task {
            let result: Result<DownloadResult, Error>
            do {
                result = .success(
                    try await self.performVerifiedDownloadWithRetries(
                        request: request,
                        progressHandler: progressHandler
                    )
                )
            } catch {
                result = .failure(error)
            }
            self.completeEntry(entryID: entryID, key: key, with: result)
        }
        inFlightEntries[key] = InFlightEntry(id: entryID, task: task, waiters: [waiterID: continuation])
    }

    /// Removes the finished transfer and resumes every waiter still attached to it.
    private func completeEntry(entryID: UUID, key: URL, with result: Result<DownloadResult, Error>) {
        guard let entry = inFlightEntries[key], entry.id == entryID else { return }
        inFlightEntries.removeValue(forKey: key)
        for continuation in entry.waiters.values {
            continuation.resume(with: result)
        }
    }

    /// Resumes a cancelled waiter immediately; cancels the transfer once nobody is waiting for it.
    private func cancelWaiter(_ waiterID: UUID, key: URL) {
        guard var entry = inFlightEntries[key],
              let continuation = entry.waiters.removeValue(forKey: waiterID) else {
            // Already resumed (transfer finished) or never registered (cancelled beforehand).
            return
        }
        continuation.resume(throwing: CancellationError())

        if entry.waiters.isEmpty {
            entry.task.cancel()
            inFlightEntries.removeValue(forKey: key)
        } else {
            inFlightEntries[key] = entry
        }
    }

    private func cachedResultIfValid(for request: DownloadRequest) -> DownloadResult? {
        let destination = request.destinationURL
        guard FileManager.default.fileExists(atPath: destination.path),
              let data = try? Data(contentsOf: destination) else {
            return nil
        }

        if let expectedSize = request.expectedSize, data.count != expectedSize {
            return nil
        }

        let actualSHA1 = SHA1Digest.hex(of: data)
        if let expectedSHA1 = request.expectedSHA1, actualSHA1 != expectedSHA1 {
            return nil
        }

        if let expectedSHA512 = request.expectedSHA512 {
            let actualSHA512 = SHA512Digest.hex(of: data)
            if actualSHA512 != expectedSHA512 {
                return nil
            }
        }

        return DownloadResult(
            request: request,
            destinationURL: destination,
            bytesWritten: Int64(data.count),
            sha1: actualSHA1,
            wasCacheHit: true
        )
    }

    private func performVerifiedDownloadWithRetries(
        request: DownloadRequest,
        progressHandler: (@Sendable (DownloadTransferState, Int64, Int64?) -> Void)?
    ) async throws -> DownloadResult {
        var transientAttempt = 0
        var checksumAttempt = 0

        while true {
            try Task.checkCancellation()
            progressHandler?(.downloading, 0, request.expectedSize.map(Int64.init))

            let response: HTTPResponse
            do {
                response = try await httpClient.data(for: HTTPRequest(url: request.url))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if transientAttempt < maxTransientRetries {
                    transientAttempt += 1
                    try await sleepBackoff(attempt: transientAttempt)
                    continue
                }
                throw DownloadError.networkFailure(
                    url: request.url.absoluteString,
                    reason: error.localizedDescription
                )
            }

            if !(200...299).contains(response.statusCode) {
                if Self.isRetryableStatus(response.statusCode), transientAttempt < maxTransientRetries {
                    transientAttempt += 1
                    try await sleepBackoff(attempt: transientAttempt)
                    continue
                }
                throw DownloadError.httpStatus(
                    url: request.url.absoluteString,
                    statusCode: response.statusCode
                )
            }

            let data = response.data
            let totalBytes = Int64(data.count)
            progressHandler?(.verifying, totalBytes, totalBytes)

            do {
                return try stageVerifyAndCommit(data: data, request: request)
            } catch let error as DownloadError {
                if case .checksumMismatch = error, checksumAttempt < maxChecksumRetries {
                    checksumAttempt += 1
                    logger.warning("Retrying checksum mismatch for \(request.title)", category: .downloads)
                    continue
                }
                throw error
            }
        }
    }

    private func stageVerifyAndCommit(
        data: Data,
        request: DownloadRequest
    ) throws -> DownloadResult {
        try Task.checkCancellation()

        let fileManager = FileManager.default
        let stagingDir = paths.stagingDirectory
        do {
            try fileManager.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        } catch {
            throw DownloadError.fileSystemFailure(path: stagingDir.path, reason: error.localizedDescription)
        }

        let tempURL = stagingDir.appendingPathComponent(".\(UUID().uuidString).part", isDirectory: false)
        defer {
            try? fileManager.removeItem(at: tempURL)
        }

        do {
            try data.write(to: tempURL, options: .atomic)
        } catch {
            throw DownloadError.fileSystemFailure(path: tempURL.path, reason: error.localizedDescription)
        }

        if let expectedSize = request.expectedSize, data.count != expectedSize {
            throw DownloadError.sizeMismatch(
                url: request.url.absoluteString,
                expected: expectedSize,
                actual: data.count
            )
        }

        let actualSHA1 = SHA1Digest.hex(of: data)
        if let expectedSHA1 = request.expectedSHA1, actualSHA1 != expectedSHA1 {
            throw DownloadError.checksumMismatch(
                url: request.url.absoluteString,
                expected: expectedSHA1,
                actual: actualSHA1
            )
        }

        if let expectedSHA512 = request.expectedSHA512 {
            let actualSHA512 = SHA512Digest.hex(of: data)
            if actualSHA512 != expectedSHA512 {
                throw DownloadError.checksumMismatch(
                    url: request.url.absoluteString,
                    expected: expectedSHA512,
                    actual: actualSHA512
                )
            }
        }

        try Task.checkCancellation()

        let destinationDir = request.destinationURL.deletingLastPathComponent()
        do {
            try fileManager.createDirectory(at: destinationDir, withIntermediateDirectories: true)
            if fileManager.fileExists(atPath: request.destinationURL.path) {
                _ = try fileManager.replaceItemAt(request.destinationURL, withItemAt: tempURL)
            } else {
                try fileManager.moveItem(at: tempURL, to: request.destinationURL)
            }
        } catch {
            throw DownloadError.fileSystemFailure(
                path: request.destinationURL.path,
                reason: error.localizedDescription
            )
        }

        return DownloadResult(
            request: request,
            destinationURL: request.destinationURL,
            bytesWritten: Int64(data.count),
            sha1: actualSHA1,
            wasCacheHit: false
        )
    }

    private func sleepBackoff(attempt: Int) async throws {
        let exponent = UInt64(max(0, attempt - 1))
        let delay = baseRetryDelayNanoseconds &* (1 &<< min(exponent, 10))
        try await Task.sleep(nanoseconds: delay)
    }

    private static func isRetryableStatus(_ statusCode: Int) -> Bool {
        statusCode == 429 || (500...599).contains(statusCode)
    }

    private static func deduplicateRequests(_ requests: [DownloadRequest]) -> [DownloadRequest] {
        var seen = Set<URL>()
        var result: [DownloadRequest] = []
        result.reserveCapacity(requests.count)
        for request in requests {
            let key = request.destinationURL.standardizedFileURL
            if seen.insert(key).inserted {
                result.append(request)
            }
        }
        return result
    }
}
