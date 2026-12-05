import Foundation
import BlocksmithDomain

/// Safe local `.blocksmith.zip` instance exporter/importer backed by macOS `/usr/bin/zip`
/// and `/usr/bin/unzip` with pre-extraction Zip-slip and symlink validation.
public actor LocalInstanceArchiver: InstanceArchiving {
    private static let standardSubdirectories = [
        "mods",
        "config",
        "saves",
        "resourcepacks",
        "shaderpacks",
    ]

    private let paths: StoragePaths
    private let subprocessRunner: SubprocessRunning
    private let logger: AppLogging
    private let zipExecutableURL: URL
    private let unzipExecutableURL: URL
    private let store = AtomicJSONFileStore()

    public init(
        paths: StoragePaths,
        subprocessRunner: SubprocessRunning = FoundationSubprocessRunner(),
        logger: AppLogging,
        zipExecutableURL: URL = URL(fileURLWithPath: "/usr/bin/zip"),
        unzipExecutableURL: URL = URL(fileURLWithPath: "/usr/bin/unzip")
    ) {
        self.paths = paths
        self.subprocessRunner = subprocessRunner
        self.logger = logger
        self.zipExecutableURL = zipExecutableURL
        self.unzipExecutableURL = unzipExecutableURL
    }

    public func exportInstance(
        _ instance: MinecraftInstance,
        to destinationURL: URL,
        options: InstanceExportOptions = InstanceExportOptions()
    ) async throws -> URL {
        try instance.validate()
        let fileManager = FileManager.default
        let stagingDir = paths.stagingDirectory.appendingPathComponent("export-\(UUID().uuidString)", isDirectory: true)

        defer {
            try? fileManager.removeItem(at: stagingDir)
        }

        do {
            try fileManager.createDirectory(at: stagingDir, withIntermediateDirectories: true)

            let manifest = BlocksmithArchiveManifest(instance: instance)
            let manifestURL = stagingDir.appendingPathComponent(BlocksmithArchiveManifest.manifestFileName, isDirectory: false)
            try store.write(manifest, to: manifestURL, fileManager: fileManager)

            let stagedGameDir = stagingDir.appendingPathComponent("minecraft", isDirectory: true)
            try fileManager.createDirectory(at: stagedGameDir, withIntermediateDirectories: true)

            let sourceGameDir = paths.gameDirectoryURL(for: instance)
            if fileManager.fileExists(atPath: sourceGameDir.path) {
                try copyExportedGameFiles(
                    from: sourceGameDir,
                    to: stagedGameDir,
                    options: options,
                    fileManager: fileManager
                )
            }

            if options.includeLogs {
                let sourceLogsDir = paths.instanceLogsDirectory(for: instance.id)
                if fileManager.fileExists(atPath: sourceLogsDir.path) {
                    let stagedLogsDir = stagingDir.appendingPathComponent("logs", isDirectory: true)
                    try fileManager.copyItem(at: sourceLogsDir, to: stagedLogsDir)
                }
            }

            let tempZipURL = stagingDir.appendingPathComponent("archive.zip", isDirectory: false)
            var zipTargets = [BlocksmithArchiveManifest.manifestFileName, "minecraft"]
            if options.includeLogs && fileManager.fileExists(atPath: stagingDir.appendingPathComponent("logs").path) {
                zipTargets.append("logs")
            }

            let zipResult = try await subprocessRunner.run(
                executableURL: zipExecutableURL,
                arguments: ["-r", "-q", tempZipURL.path] + zipTargets,
                workingDirectoryURL: stagingDir
            )
            guard zipResult.exitCode == 0 else {
                let reason = [zipResult.stderr, zipResult.stdout].joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                throw InstanceError.archiveOperationFailed(
                    path: destinationURL.path,
                    reason: reason.isEmpty ? "zip exited with status \(zipResult.exitCode)" : reason
                )
            }

            let parentDir = destinationURL.deletingLastPathComponent()
            try fileManager.createDirectory(at: parentDir, withIntermediateDirectories: true)
            if fileManager.fileExists(atPath: destinationURL.path) {
                _ = try fileManager.replaceItemAt(destinationURL, withItemAt: tempZipURL)
            } else {
                try fileManager.moveItem(at: tempZipURL, to: destinationURL)
            }

            logger.info("Exported instance \(instance.id.uuidString) to \(destinationURL.lastPathComponent)", category: .instances)
            return destinationURL
        } catch let error as InstanceError {
            throw error
        } catch {
            throw InstanceError.archiveOperationFailed(path: destinationURL.path, reason: error.localizedDescription)
        }
    }

    public func importInstance(
        from archiveURL: URL,
        resolvedName: String? = nil
    ) async throws -> MinecraftInstance {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: archiveURL.path) else {
            throw InstanceError.invalidArchive(path: archiveURL.path, reason: "Archive file does not exist.")
        }

        try await validateArchiveSafety(at: archiveURL)

        let stagingDir = paths.stagingDirectory.appendingPathComponent("import-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? fileManager.removeItem(at: stagingDir)
        }

        do {
            try fileManager.createDirectory(at: stagingDir, withIntermediateDirectories: true)

            let unzipResult = try await subprocessRunner.run(
                executableURL: unzipExecutableURL,
                arguments: ["-q", "-o", archiveURL.path, "-d", stagingDir.path],
                workingDirectoryURL: nil
            )
            guard unzipResult.exitCode == 0 else {
                let reason = [unzipResult.stderr, unzipResult.stdout].joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                throw InstanceError.invalidArchive(
                    path: archiveURL.path,
                    reason: reason.isEmpty ? "Failed to extract archive (exit \(unzipResult.exitCode))." : reason
                )
            }

            let manifestURL = stagingDir.appendingPathComponent(BlocksmithArchiveManifest.manifestFileName, isDirectory: false)
            guard fileManager.fileExists(atPath: manifestURL.path) else {
                throw InstanceError.invalidArchive(
                    path: archiveURL.path,
                    reason: "Missing \(BlocksmithArchiveManifest.manifestFileName) manifest."
                )
            }

            let manifest = try store.read(
                BlocksmithArchiveManifest.self,
                from: manifestURL,
                maxSchemaVersion: BlocksmithArchiveManifest.currentSchemaVersion
            )
            guard manifest.format == BlocksmithArchiveManifest.formatIdentifier else {
                throw InstanceError.invalidArchive(
                    path: archiveURL.path,
                    reason: "Unsupported archive format \"\(manifest.format)\"."
                )
            }

            let chosenName = (resolvedName?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap {
                $0.isEmpty ? nil : $0
            } ?? manifest.instance.name

            // Mint a fresh UUID and strip host-specific Java paths and play timestamps.
            let importedInstance = MinecraftInstance(
                schemaVersion: MinecraftInstance.currentSchemaVersion,
                id: UUID(),
                name: chosenName,
                gameVersion: manifest.instance.gameVersion,
                loader: manifest.instance.loader,
                javaPath: nil,
                minimumMemoryMB: manifest.instance.minimumMemoryMB,
                maximumMemoryMB: manifest.instance.maximumMemoryMB,
                jvmArguments: manifest.instance.jvmArguments,
                gameArguments: manifest.instance.gameArguments,
                relativeGameDirectory: MinecraftInstance.defaultRelativeGameDirectory,
                iconName: manifest.instance.iconName,
                modpack: manifest.instance.modpack,
                createdAt: Date(),
                lastPlayedAt: nil
            )
            try importedInstance.validate()

            try installExtractedFiles(from: stagingDir, for: importedInstance, fileManager: fileManager)
            logger.info("Imported instance \(importedInstance.id.uuidString) from \(archiveURL.lastPathComponent)", category: .instances)
            return importedInstance
        } catch let error as InstanceError {
            throw error
        } catch let error as StorageError {
            throw InstanceError.invalidArchive(path: archiveURL.path, reason: error.localizedDescription)
        } catch {
            throw InstanceError.archiveOperationFailed(path: archiveURL.path, reason: error.localizedDescription)
        }
    }

    // MARK: - Helpers

    private func validateArchiveSafety(at archiveURL: URL) async throws {
        let namesResult = try await subprocessRunner.run(
            executableURL: unzipExecutableURL,
            arguments: ["-Z", "-1", archiveURL.path],
            workingDirectoryURL: nil
        )
        guard namesResult.exitCode == 0 else {
            let reason = [namesResult.stderr, namesResult.stdout].joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            throw InstanceError.invalidArchive(
                path: archiveURL.path,
                reason: reason.isEmpty ? "Unable to inspect ZIP archive entries." : reason
            )
        }

        let entryPaths = namesResult.stdout
            .split(whereSeparator: \.isNewline)
            .map(String.init)
        try ArchivePathValidator.validateEntryPaths(entryPaths)

        let infoResult = try await subprocessRunner.run(
            executableURL: unzipExecutableURL,
            arguments: ["-Z", archiveURL.path],
            workingDirectoryURL: nil
        )
        if infoResult.exitCode == 0 {
            try ArchivePathValidator.validateZipInfoListing(infoResult.stdout)
        }

        guard entryPaths.contains(BlocksmithArchiveManifest.manifestFileName) else {
            throw InstanceError.invalidArchive(
                path: archiveURL.path,
                reason: "Missing \(BlocksmithArchiveManifest.manifestFileName) manifest."
            )
        }
    }

    private func copyExportedGameFiles(
        from sourceDir: URL,
        to targetDir: URL,
        options: InstanceExportOptions,
        fileManager: FileManager
    ) throws {
        let entries = try fileManager.contentsOfDirectory(
            at: sourceDir,
            includingPropertiesForKeys: nil,
            options: []
        )

        for entry in entries {
            let name = entry.lastPathComponent
            if shouldSkipGameEntry(named: name, options: options) {
                continue
            }
            try fileManager.copyItem(at: entry, to: targetDir.appendingPathComponent(name))
        }
    }

    private func shouldSkipGameEntry(named name: String, options: InstanceExportOptions) -> Bool {
        switch name {
        case ".DS_Store", "session.lock", "crash-reports":
            return true
        case "logs":
            return !options.includeLogs
        case "saves":
            return !options.includeSaves
        case "mods":
            return !options.includeMods
        case "config":
            return !options.includeConfig
        case "resourcepacks":
            return !options.includeResourcePacks
        case "shaderpacks":
            return !options.includeShaderPacks
        default:
            return false
        }
    }

    private func installExtractedFiles(
        from stagingDir: URL,
        for instance: MinecraftInstance,
        fileManager: FileManager
    ) throws {
        let targetInstanceDir = paths.instanceDirectory(for: instance.id)
        let targetMetadataDir = paths.instanceMetadataDirectory(for: instance.id)
        let targetLogsDir = paths.instanceLogsDirectory(for: instance.id)
        let targetGameDir = paths.gameDirectoryURL(for: instance)

        do {
            try fileManager.createDirectory(at: targetInstanceDir, withIntermediateDirectories: true)
            try fileManager.createDirectory(at: targetMetadataDir, withIntermediateDirectories: true)
            try fileManager.createDirectory(at: targetLogsDir, withIntermediateDirectories: true)
            try fileManager.createDirectory(at: targetGameDir, withIntermediateDirectories: true)

            let stagedMinecraftDir = stagingDir.appendingPathComponent("minecraft", isDirectory: true)
            if fileManager.fileExists(atPath: stagedMinecraftDir.path) {
                let entries = try fileManager.contentsOfDirectory(
                    at: stagedMinecraftDir,
                    includingPropertiesForKeys: nil,
                    options: []
                )
                for entry in entries {
                    let name = entry.lastPathComponent
                    if name == ".DS_Store" || name == "session.lock" {
                        continue
                    }
                    try fileManager.copyItem(at: entry, to: targetGameDir.appendingPathComponent(name))
                }
            }

            for subdirectory in Self.standardSubdirectories {
                let target = targetGameDir.appendingPathComponent(subdirectory, isDirectory: true)
                try fileManager.createDirectory(at: target, withIntermediateDirectories: true)
            }

            try store.write(instance, to: paths.instanceConfigURL(for: instance.id), fileManager: fileManager)
        } catch {
            try? fileManager.removeItem(at: targetInstanceDir)
            throw error
        }
    }
}
