import Foundation
import BlocksmithDomain

/// Manages artifact paths, temporary installation staging directories, and startup orphan cleanup.
public actor StorageMaintenance: StagingManaging, ArtifactPathResolving {
    private let paths: StoragePaths
    private let logger: AppLogging
    private let fileStore = AtomicJSONFileStore()

    public init(paths: StoragePaths, logger: AppLogging) {
        self.paths = paths
        self.logger = logger
    }

    nonisolated public func clientJARURL(versionID: String) -> URL {
        paths.versionsDirectory
            .appendingPathComponent(versionID, isDirectory: true)
            .appendingPathComponent("\(versionID).jar", isDirectory: false)
    }

    nonisolated public func libraryURL(relativePath: String) -> URL {
        appendRelativePath(relativePath, to: paths.librariesDirectory)
    }

    nonisolated public func assetObjectURL(relativeObjectPath: String) -> URL {
        appendRelativePath(relativeObjectPath, to: paths.assetObjectsDirectory)
    }

    nonisolated public func instanceResolvedProfileURL(instanceID: UUID) -> URL {
        paths.instanceMetadataDirectory(for: instanceID)
            .appendingPathComponent("resolved_version.json", isDirectory: false)
    }

    public func createStagingDirectory(operationID: UUID) async throws -> URL {
        let directory = paths.stagingDirectory.appendingPathComponent(operationID.uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            return directory
        } catch {
            throw StorageError.ioFailure(path: directory.path, reason: error.localizedDescription)
        }
    }

    public func cleanupStagingDirectory(operationID: UUID) async {
        let directory = paths.stagingDirectory.appendingPathComponent(operationID.uuidString, isDirectory: true)
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        try? FileManager.default.removeItem(at: directory)
    }

    @discardableResult
    public func cleanupOrphanedStagingDirectories() async -> Int {
        let fileManager = FileManager.default
        let stagingDir = paths.stagingDirectory
        guard fileManager.fileExists(atPath: stagingDir.path) else {
            return 0
        }

        guard let entries = try? fileManager.contentsOfDirectory(
            at: stagingDir,
            includingPropertiesForKeys: nil,
            options: []
        ) else {
            return 0
        }

        var removedCount = 0
        for entry in entries {
            do {
                try fileManager.removeItem(at: entry)
                removedCount += 1
            } catch {
                logger.warning("Failed to remove orphaned staging item at \(entry.path)", category: .storage)
            }
        }

        if removedCount > 0 {
            logger.info("Cleaned up \(removedCount) orphaned staging item(s)", category: .storage)
        }
        return removedCount
    }

    public func commitResolvedProfile(
        _ snapshot: ResolvedMinecraftVersionSnapshot,
        for instanceID: UUID,
        operationID: UUID
    ) async throws {
        let stagingDir = try await createStagingDirectory(operationID: operationID)
        let stagedFile = stagingDir.appendingPathComponent("resolved_version.json", isDirectory: false)
        try fileStore.write(snapshot, to: stagedFile)

        let destinationURL = instanceResolvedProfileURL(instanceID: instanceID)
        let destinationDir = destinationURL.deletingLastPathComponent()
        let fileManager = FileManager.default
        do {
            try fileManager.createDirectory(at: destinationDir, withIntermediateDirectories: true)
            if fileManager.fileExists(atPath: destinationURL.path) {
                _ = try fileManager.replaceItemAt(destinationURL, withItemAt: stagedFile)
            } else {
                try fileManager.moveItem(at: stagedFile, to: destinationURL)
            }
        } catch {
            throw StorageError.ioFailure(path: destinationURL.path, reason: error.localizedDescription)
        }
    }

    private nonisolated func appendRelativePath(_ relativePath: String, to baseURL: URL) -> URL {
        let segments = relativePath.split(separator: "/").map(String.init)
        guard let lastSegment = segments.last else {
            return baseURL
        }
        let parent = segments.dropLast().reduce(baseURL) { partial, segment in
            partial.appendingPathComponent(segment, isDirectory: true)
        }
        return parent.appendingPathComponent(lastSegment, isDirectory: false)
    }
}
