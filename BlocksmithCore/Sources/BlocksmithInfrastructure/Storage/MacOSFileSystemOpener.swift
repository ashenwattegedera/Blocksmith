import Foundation
import BlocksmithDomain

/// macOS `FileSystemOpening` implementation delegating to `/usr/bin/open` without importing `AppKit`.
public struct MacOSFileSystemOpener: FileSystemOpening, Sendable {
    public init() {}

    public func openDirectory(at url: URL) throws {
        guard url.isFileURL else {
            throw StorageError.ioFailure(path: url.absoluteString, reason: "Expected a local file URL.")
        }

        let standardized = url.standardizedFileURL
        do {
            try FileManager.default.createDirectory(at: standardized, withIntermediateDirectories: true)
        } catch {
            throw StorageError.ioFailure(path: standardized.path, reason: error.localizedDescription)
        }

        try launchOpen(for: standardized)
    }

    public func openFile(at url: URL) throws {
        guard url.isFileURL else {
            throw StorageError.ioFailure(path: url.absoluteString, reason: "Expected a local file URL.")
        }

        let standardized = url.standardizedFileURL
        guard FileManager.default.fileExists(atPath: standardized.path) else {
            throw StorageError.ioFailure(path: standardized.path, reason: "The requested file does not exist.")
        }

        try launchOpen(for: standardized)
    }

    private func launchOpen(for standardizedURL: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = [standardizedURL.path]

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            throw StorageError.ioFailure(path: standardizedURL.path, reason: error.localizedDescription)
        }

        guard process.terminationStatus == 0 else {
            throw StorageError.ioFailure(
                path: standardizedURL.path,
                reason: "`open` exited with status code \(process.terminationStatus)."
            )
        }
    }
}
