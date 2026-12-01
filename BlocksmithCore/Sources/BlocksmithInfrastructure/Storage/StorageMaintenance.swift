import Foundation
import BlocksmithDomain

/// Manages artifact paths, temporary installation staging directories, startup orphan cleanup,
/// and launch directory preparation.
public actor StorageMaintenance: StagingManaging, ArtifactPathResolving, LaunchFilesystemPreparing {
    private let paths: StoragePaths
    private let subprocessRunner: SubprocessRunning
    private let unzipExecutableURL: URL
    private let logger: AppLogging
    private let fileStore = AtomicJSONFileStore()

    public init(
        paths: StoragePaths,
        subprocessRunner: SubprocessRunning = FoundationSubprocessRunner(),
        unzipExecutableURL: URL = URL(fileURLWithPath: "/usr/bin/unzip"),
        logger: AppLogging
    ) {
        self.paths = paths
        self.subprocessRunner = subprocessRunner
        self.unzipExecutableURL = unzipExecutableURL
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

    nonisolated public func instanceLoaderProfileURL(instanceID: UUID) -> URL {
        paths.instanceMetadataDirectory(for: instanceID)
            .appendingPathComponent("loader_profile.json", isDirectory: false)
    }

    nonisolated public func librariesDirectoryURL() -> URL {
        paths.librariesDirectory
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

    public func commitLoaderProfile(
        _ profile: MinecraftVersionMetadata,
        for instanceID: UUID,
        operationID: UUID
    ) async throws {
        let stagingDir = try await createStagingDirectory(operationID: operationID)
        let stagedFile = stagingDir.appendingPathComponent("loader_profile.json", isDirectory: false)
        try fileStore.write(profile, to: stagedFile)

        let destinationURL = instanceLoaderProfileURL(instanceID: instanceID)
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

    // MARK: - LaunchFilesystemPreparing

    nonisolated public var assetsRootURL: URL {
        paths.assetsDirectory
    }

    nonisolated public var librariesRootURL: URL {
        paths.librariesDirectory
    }

    nonisolated public func nativesDirectoryURL(for instanceID: UUID, versionID: String) -> URL {
        paths.instanceDirectory(for: instanceID)
            .appendingPathComponent("natives", isDirectory: true)
            .appendingPathComponent(versionID, isDirectory: true)
    }

    nonisolated public func instanceLogsDirectoryURL(for instanceID: UUID) -> URL {
        paths.instanceLogsDirectory(for: instanceID)
    }

    nonisolated public func fileExists(at url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    public func loadLoaderProfile(for instanceID: UUID) async throws -> MinecraftVersionMetadata? {
        let profileURL = instanceLoaderProfileURL(instanceID: instanceID)
        guard FileManager.default.fileExists(atPath: profileURL.path) else {
            return nil
        }
        let data: Data
        do {
            data = try Data(contentsOf: profileURL)
        } catch {
            throw StorageError.ioFailure(path: profileURL.path, reason: error.localizedDescription)
        }
        do {
            return try MojangJSONDecoder.makeDecoder().decode(MinecraftVersionMetadata.self, from: data)
        } catch {
            throw StorageError.corruptJSON(path: profileURL.path, reason: error.localizedDescription)
        }
    }

    public func prepareLaunchDirectories(
        gameDirectoryURL: URL,
        nativesDirectoryURL: URL,
        logsDirectoryURL: URL
    ) async throws {
        let fileManager = FileManager.default
        for directory in [gameDirectoryURL, nativesDirectoryURL, logsDirectoryURL] {
            do {
                try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            } catch {
                throw StorageError.ioFailure(path: directory.path, reason: error.localizedDescription)
            }
        }
    }

    public func extractNativeLibraries(
        _ archives: [NativeLibraryExtractionItem],
        into destinationURL: URL
    ) async throws {
        guard !archives.isEmpty else { return }

        let fileManager = FileManager.default
        do {
            try fileManager.createDirectory(at: destinationURL, withIntermediateDirectories: true)
        } catch {
            throw StorageError.ioFailure(path: destinationURL.path, reason: error.localizedDescription)
        }

        for item in archives {
            let namesResult = try await subprocessRunner.run(
                executableURL: unzipExecutableURL,
                arguments: ["-Z", "-1", item.archiveURL.path],
                workingDirectoryURL: nil
            )
            guard namesResult.exitCode == 0 else {
                throw LaunchError.processLaunchFailed(
                    reason: "Failed to inspect native archive \(item.archiveURL.lastPathComponent)"
                )
            }

            let entryPaths = namesResult.stdout.split(whereSeparator: \.isNewline).map(String.init)
            try ArchivePathValidator.validateEntryPaths(entryPaths)

            let infoResult = try await subprocessRunner.run(
                executableURL: unzipExecutableURL,
                arguments: ["-Z", item.archiveURL.path],
                workingDirectoryURL: nil
            )
            if infoResult.exitCode == 0 {
                try ArchivePathValidator.validateZipInfoListing(infoResult.stdout)
            }

            var arguments = ["-q", "-o", item.archiveURL.path, "-d", destinationURL.path]
            if !item.excludes.isEmpty {
                arguments.append("-x")
                for exclude in item.excludes where !exclude.isEmpty {
                    arguments.append(exclude.hasSuffix("/") ? "\(exclude)*" : exclude)
                }
            }

            let extractResult = try await subprocessRunner.run(
                executableURL: unzipExecutableURL,
                arguments: arguments,
                workingDirectoryURL: nil
            )
            guard extractResult.exitCode == 0 else {
                let reason = [extractResult.stderr, extractResult.stdout]
                    .joined(separator: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                throw LaunchError.processLaunchFailed(
                    reason: reason.isEmpty
                        ? "Failed to extract native archive \(item.archiveURL.lastPathComponent)"
                        : reason
                )
            }
        }
    }
}
