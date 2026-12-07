import Foundation
import BlocksmithDomain

/// Coordinates modpack catalog search, archive inspection/extraction, verified mod downloads,
/// override application, incremental updates, and `.mrpack`/`.blocksmith.zip` export.
public final class ModpackCoordinator: ModpackCoordinating, Sendable {
    private let providerRegistry: ModpackProviderRegistry
    private let archiveHandler: ModpackArchiveHandling
    private let curseForgeFileResolver: (any CurseForgeModpackFileResolving)?
    private let instanceRepository: InstanceRepository
    private let settingsRepository: SettingsRepository
    private let contentRepository: InstanceContentRepository
    private let downloader: Downloading
    private let instanceArchiver: (any InstanceArchiving)?
    private let runningProcessChecker: (any RunningProcessChecking)?
    private let logger: AppLogging

    public init(
        providerRegistry: ModpackProviderRegistry,
        archiveHandler: ModpackArchiveHandling,
        curseForgeFileResolver: (any CurseForgeModpackFileResolving)? = nil,
        instanceRepository: InstanceRepository,
        settingsRepository: SettingsRepository,
        contentRepository: InstanceContentRepository,
        downloader: Downloading,
        instanceArchiver: (any InstanceArchiving)? = nil,
        runningProcessChecker: (any RunningProcessChecking)? = nil,
        logger: AppLogging
    ) {
        self.providerRegistry = providerRegistry
        self.archiveHandler = archiveHandler
        self.curseForgeFileResolver = curseForgeFileResolver
        self.instanceRepository = instanceRepository
        self.settingsRepository = settingsRepository
        self.contentRepository = contentRepository
        self.downloader = downloader
        self.instanceArchiver = instanceArchiver
        self.runningProcessChecker = runningProcessChecker
        self.logger = logger
    }

    public func isProviderConfigured(_ provider: ModpackProviderType) -> Bool {
        providerRegistry.isConfigured(provider)
    }

    public func search(query: String, provider: ModpackProviderType) async throws -> [Modpack] {
        let client = try providerRegistry.provider(for: provider)
        return try await client.search(query: query)
    }

    public func versions(for modpack: Modpack) async throws -> [ModpackVersion] {
        let client = try providerRegistry.provider(for: modpack.provider)
        return try await client.getVersions(for: modpack)
    }

    public func importModpack(from archiveURL: URL, nameOverride: String? = nil) async throws -> MinecraftInstance {
        try await importModpack(from: archiveURL, nameOverride: nameOverride, progress: nil)
    }

    public func importModpack(
        from archiveURL: URL,
        nameOverride: String? = nil,
        progress: (@Sendable (ModpackInstallProgress) -> Void)?
    ) async throws -> MinecraftInstance {
        let stagingDir = try await archiveHandler.createStagingDirectory(prefix: "modpack-import")
        var didCreateInstanceDirectory = false
        var createdInstanceID: UUID?

        do {
            progress?(ModpackInstallProgress(stage: .extractingArchive, fractionCompleted: 0.22))
            let parsed = try await archiveHandler.inspectAndExtractArchive(at: archiveURL, into: stagingDir)
            let existing = try await instanceRepository.listInstances()
            let chosenName = resolveUniqueInstanceName(
                requested: nameOverride,
                fallback: parsed.name,
                existing: existing
            )

            if parsed.format == .blocksmithArchive, let instanceArchiver {
                await archiveHandler.removeItem(at: stagingDir)
                let imported = try await instanceArchiver.importInstance(from: archiveURL, resolvedName: chosenName)
                progress?(ModpackInstallProgress(stage: .finalizing, fractionCompleted: 1.0))
                return imported
            }

            let settings = try await settingsRepository.loadSettings()
            let maxMemory = max(
                settings.defaultMinimumMemoryMB,
                parsed.recommendedMemoryMB ?? settings.defaultMaximumMemoryMB
            )

            var instance = MinecraftInstance(
                name: chosenName,
                gameVersion: parsed.gameVersion,
                loader: parsed.loader,
                minimumMemoryMB: settings.defaultMinimumMemoryMB,
                maximumMemoryMB: maxMemory,
                jvmArguments: parsed.jvmArguments,
                iconName: "shippingbox.fill"
            )
            try instance.validate()
            try await instanceRepository.saveInstance(instance)
            createdInstanceID = instance.id
            didCreateInstanceDirectory = true

            let gameDirectory = instanceRepository.gameDirectoryURL(for: instance)
            let requiredFiles = parsed.files.filter(\.required)
            let downloadedFiles = try await downloadReferencedFiles(
                requiredFiles,
                packTitle: parsed.name,
                into: gameDirectory,
                progress: progress
            )
            progress?(
                ModpackInstallProgress(
                    stage: .applyingOverrides,
                    fractionCompleted: 0.94,
                    completedFiles: requiredFiles.count,
                    totalFiles: requiredFiles.count
                )
            )
            let overrideFiles = try await archiveHandler.applyOverrides(
                from: stagingDir,
                overrideDirectories: parsed.overrideRootDirectories,
                into: gameDirectory
            )

            let mergedManaged = mergeManagedFiles(downloaded: downloadedFiles, overrides: overrideFiles)
            instance.modpack = ModpackMetadata(
                provider: parsed.provider,
                format: parsed.format,
                projectID: parsed.projectID,
                versionID: parsed.versionID,
                versionName: parsed.versionName,
                packName: chosenName,
                author: parsed.author,
                sourceURL: parsed.sourceURL,
                installedAt: Date(),
                managedFiles: mergedManaged
            )
            try await instanceRepository.saveInstance(instance)
            await archiveHandler.removeItem(at: stagingDir)

            progress?(
                ModpackInstallProgress(
                    stage: .finalizing,
                    fractionCompleted: 1.0,
                    completedFiles: requiredFiles.count,
                    totalFiles: requiredFiles.count
                )
            )

            logger.info(
                "Imported modpack \"\(instance.name)\" (\(parsed.format.displayName), \(mergedManaged.count) files)",
                category: .modpacks
            )
            return instance
        } catch {
            await archiveHandler.removeItem(at: stagingDir)
            if didCreateInstanceDirectory, let createdInstanceID {
                try? await instanceRepository.deleteInstance(id: createdInstanceID)
            }
            throw error
        }
    }

    public func installModpack(
        _ modpack: Modpack,
        version: ModpackVersion? = nil,
        nameOverride: String? = nil
    ) async throws -> MinecraftInstance {
        try await installModpack(modpack, version: version, nameOverride: nameOverride, progress: nil)
    }

    public func installModpack(
        _ modpack: Modpack,
        version: ModpackVersion? = nil,
        nameOverride: String? = nil,
        progress: (@Sendable (ModpackInstallProgress) -> Void)?
    ) async throws -> MinecraftInstance {
        progress?(ModpackInstallProgress(stage: .resolvingVersion, fractionCompleted: 0.05))
        let provider = try providerRegistry.provider(for: modpack.provider)
        let selectedVersion: ModpackVersion
        if let version {
            selectedVersion = version
        } else {
            let candidates = try await provider.getVersions(for: modpack)
            guard let preferred = candidates.first(where: { $0.downloadURL != nil }) ?? candidates.first else {
                throw ModpackError.noCompatibleVersion(packName: modpack.title)
            }
            selectedVersion = preferred
        }

        progress?(ModpackInstallProgress(stage: .downloadingArchive, fractionCompleted: 0.12))
        let archiveURL = try await provider.download(selectedVersion)
        let remappedProgress: (@Sendable (ModpackInstallProgress) -> Void)?
        if let progress {
            remappedProgress = { inner in
                let fraction = 0.18 + (inner.fractionCompleted * 0.80)
                progress(
                    ModpackInstallProgress(
                        stage: inner.stage,
                        fractionCompleted: fraction,
                        completedFiles: inner.completedFiles,
                        totalFiles: inner.totalFiles,
                        currentFileName: inner.currentFileName
                    )
                )
            }
        } else {
            remappedProgress = nil
        }
        var imported = try await importModpack(
            from: archiveURL,
            nameOverride: nameOverride ?? modpack.title,
            progress: remappedProgress
        )
        if var metadata = imported.modpack {
            metadata.projectID = modpack.projectID
            metadata.versionID = selectedVersion.id
            metadata.versionName = selectedVersion.versionNumber
            metadata.packName = modpack.title
            metadata.author = modpack.author
            metadata.sourceURL = modpack.webURL
            imported.modpack = metadata
            try await instanceRepository.saveInstance(imported)
        }
        progress?(
            ModpackInstallProgress(
                stage: .finalizing,
                fractionCompleted: 1.0
            )
        )
        return imported
    }

    public func checkForUpdate(for instance: MinecraftInstance) async throws -> ModpackVersion? {
        guard let metadata = instance.modpack else {
            throw ModpackError.notAModpackInstance(instance.id)
        }
        guard let projectID = metadata.projectID, !projectID.isEmpty, metadata.provider.supportsRemoteCatalog else {
            throw ModpackError.updateSourceUnavailable(instance.name)
        }

        let lookup = Modpack(
            provider: metadata.provider,
            projectID: projectID,
            slug: projectID,
            title: metadata.packName,
            summary: "",
            author: metadata.author ?? ""
        )
        let versions = try await versions(for: lookup)
        guard let latest = versions.first else {
            return nil
        }
        if let currentVersionID = metadata.versionID, latest.id == currentVersionID {
            return nil
        }
        if latest.versionNumber == metadata.versionName {
            return nil
        }
        return latest
    }

    public func previewUpdateDiff(
        for instance: MinecraftInstance,
        targetArchiveURL: URL
    ) async throws -> ModpackUpdateDiff {
        guard let metadata = instance.modpack else {
            throw ModpackError.notAModpackInstance(instance.id)
        }
        let stagingDir = try await archiveHandler.createStagingDirectory(prefix: "modpack-diff")
        defer {
            Task { await archiveHandler.removeItem(at: stagingDir) }
        }
        let parsed = try await archiveHandler.inspectAndExtractArchive(at: targetArchiveURL, into: stagingDir)
        return ModpackDiffCalculator.computeDiff(currentMetadata: metadata, targetArchive: parsed)
    }

    public func updateModpack(
        for instanceID: UUID,
        to version: ModpackVersion
    ) async throws -> MinecraftInstance {
        if await runningProcessChecker?.isRunning(instanceID: instanceID) == true {
            throw InstanceError.instanceCurrentlyRunning(instanceID)
        }

        let instance = try await instanceRepository.loadInstance(id: instanceID)
        guard let metadata = instance.modpack else {
            throw ModpackError.notAModpackInstance(instanceID)
        }

        let provider = try providerRegistry.provider(for: version.provider)
        let archiveURL = try await provider.download(version)
        var updated = try await updateModpack(for: instanceID, fromArchiveURL: archiveURL)

        if var updatedMetadata = updated.modpack {
            updatedMetadata.projectID = version.projectID
            updatedMetadata.versionID = version.id
            updatedMetadata.versionName = version.versionNumber
            updatedMetadata.packName = metadata.packName
            updatedMetadata.author = metadata.author
            updatedMetadata.sourceURL = metadata.sourceURL
            updated.modpack = updatedMetadata
            try await instanceRepository.saveInstance(updated)
        }
        return updated
    }

    public func updateModpack(
        for instanceID: UUID,
        fromArchiveURL: URL
    ) async throws -> MinecraftInstance {
        if await runningProcessChecker?.isRunning(instanceID: instanceID) == true {
            throw InstanceError.instanceCurrentlyRunning(instanceID)
        }

        var instance = try await instanceRepository.loadInstance(id: instanceID)
        guard let currentMetadata = instance.modpack else {
            throw ModpackError.notAModpackInstance(instanceID)
        }

        let stagingDir = try await archiveHandler.createStagingDirectory(prefix: "modpack-update")
        do {
            let parsed = try await archiveHandler.inspectAndExtractArchive(at: fromArchiveURL, into: stagingDir)
            let diff = ModpackDiffCalculator.computeDiff(currentMetadata: currentMetadata, targetArchive: parsed)
            let gameDirectory = instanceRepository.gameDirectoryURL(for: instance)

            try await archiveHandler.removeManagedFiles(diff.filesToRemove, from: gameDirectory)

            let updatedDownloads = try await downloadReferencedFiles(
                diff.filesToAdd + diff.filesToUpdate,
                packTitle: currentMetadata.packName,
                into: gameDirectory
            )
            let overrideFiles = try await archiveHandler.applyOverrides(
                from: stagingDir,
                overrideDirectories: parsed.overrideRootDirectories,
                into: gameDirectory
            )

            let removedSet = Set(diff.filesToRemove)
            let retainedNonOverrides = currentMetadata.managedFiles.filter {
                !$0.isOverride && !removedSet.contains($0.relativePath)
            }
            let combinedDownloaded = mergeManagedFiles(downloaded: retainedNonOverrides + updatedDownloads, overrides: [])
            let finalManaged = mergeManagedFiles(downloaded: combinedDownloaded, overrides: overrideFiles)

            instance.gameVersion = parsed.gameVersion
            instance.loader = parsed.loader
            instance.modpack = ModpackMetadata(
                provider: currentMetadata.provider,
                format: parsed.format,
                projectID: parsed.projectID ?? currentMetadata.projectID,
                versionID: parsed.versionID ?? currentMetadata.versionID,
                versionName: parsed.versionName,
                packName: currentMetadata.packName,
                author: parsed.author ?? currentMetadata.author,
                sourceURL: parsed.sourceURL ?? currentMetadata.sourceURL,
                installedAt: Date(),
                managedFiles: finalManaged
            )
            try await instanceRepository.saveInstance(instance)
            await archiveHandler.removeItem(at: stagingDir)

            logger.info(
                "Updated modpack \"\(instance.name)\" to \(parsed.versionName) (+\(diff.filesToAdd.count) ~\(diff.filesToUpdate.count) -\(diff.filesToRemove.count))",
                category: .modpacks
            )
            return instance
        } catch {
            await archiveHandler.removeItem(at: stagingDir)
            throw error
        }
    }

    public func exportModpack(
        instanceID: UUID,
        to destinationURL: URL,
        format: ModpackExportFormat
    ) async throws -> URL {
        if await runningProcessChecker?.isRunning(instanceID: instanceID) == true {
            throw InstanceError.instanceCurrentlyRunning(instanceID)
        }

        let instance = try await instanceRepository.loadInstance(id: instanceID)
        switch format {
        case .blocksmithZip:
            guard let instanceArchiver else {
                throw ModpackError.archiveOperationFailed(
                    path: destinationURL.path,
                    reason: "Instance archiver is not configured."
                )
            }
            return try await instanceArchiver.exportInstance(instance, to: destinationURL, options: InstanceExportOptions())
        case .modrinthMrpack:
            let manifest = try await contentRepository.loadManifest(for: instance.id)
            let gameDir = instanceRepository.gameDirectoryURL(for: instance)
            return try await archiveHandler.exportMrpack(
                instance: instance,
                gameDirectory: gameDir,
                installedManifest: manifest,
                to: destinationURL
            )
        }
    }

    // MARK: - Helpers

    private func downloadReferencedFiles(
        _ references: [ModpackFileReference],
        packTitle: String,
        into gameDirectory: URL,
        progress: (@Sendable (ModpackInstallProgress) -> Void)? = nil
    ) async throws -> [ModpackManagedFile] {
        var installed: [ModpackManagedFile] = []
        let total = references.count

        for (index, file) in references.enumerated() {
            let normalizedPath = file.relativePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            do {
                try ArchivePathValidator.validateEntryPaths([normalizedPath])
            } catch let InstanceError.unsafeArchiveEntry(path) {
                throw ModpackError.unsafeArchiveEntry(path: path)
            }

            let fileName = URL(fileURLWithPath: normalizedPath).lastPathComponent
            let startFraction = total > 0 ? 0.25 + (Double(index) / Double(total)) * 0.65 : 0.90
            progress?(
                ModpackInstallProgress(
                    stage: .downloadingFiles,
                    fractionCompleted: startFraction,
                    completedFiles: index,
                    totalFiles: total,
                    currentFileName: fileName
                )
            )

            if !file.downloads.isEmpty {
                let destinationURL = gameDirectory.appendingPathComponent(normalizedPath, isDirectory: false)
                let result = try await downloadWithFallbackURLs(
                    urls: file.downloads,
                    title: destinationURL.lastPathComponent,
                    subtitle: packTitle,
                    destinationURL: destinationURL,
                    sha1: file.sha1,
                    sha512: file.sha512,
                    size: file.fileSize
                )
                installed.append(
                    ModpackManagedFile(
                        relativePath: normalizedPath,
                        sha1: file.sha1 ?? result.sha1,
                        sha512: file.sha512,
                        fileSize: file.fileSize ?? Int(result.bytesWritten),
                        isOverride: false
                    )
                )
            } else if let cfProjectID = file.curseForgeProjectID, let cfFileID = file.curseForgeFileID {
                guard let curseForgeFileResolver else {
                    throw ModpackError.curseForgeAPIKeyMissing
                }
                let resolved = try await curseForgeFileResolver.resolveFile(projectID: cfProjectID, fileID: cfFileID)
                guard let downloadURL = resolved.url else {
                    throw ModpackError.externalDownloadRequired(projectName: resolved.filename, url: resolved.webURL)
                }

                let validFilename = try ContentFilenameValidator.validate(resolved.filename)
                let resolvedRelativePath = "mods/\(validFilename)"
                let destinationURL = gameDirectory.appendingPathComponent(resolvedRelativePath, isDirectory: false)
                let result = try await downloader.download(
                    DownloadRequest(
                        title: validFilename,
                        subtitle: packTitle,
                        category: .modpack,
                        url: downloadURL,
                        destinationURL: destinationURL,
                        expectedSHA1: resolved.sha1,
                        expectedSHA512: nil,
                        expectedSize: resolved.fileSize
                    )
                )
                installed.append(
                    ModpackManagedFile(
                        relativePath: resolvedRelativePath,
                        sha1: resolved.sha1 ?? result.sha1,
                        sha512: nil,
                        fileSize: resolved.fileSize ?? Int(result.bytesWritten),
                        isOverride: false
                    )
                )
            }

            let doneFraction = total > 0 ? 0.25 + (Double(index + 1) / Double(total)) * 0.65 : 0.90
            progress?(
                ModpackInstallProgress(
                    stage: .downloadingFiles,
                    fractionCompleted: doneFraction,
                    completedFiles: index + 1,
                    totalFiles: total,
                    currentFileName: fileName
                )
            )
        }

        return installed
    }

    private func downloadWithFallbackURLs(
        urls: [URL],
        title: String,
        subtitle: String,
        destinationURL: URL,
        sha1: String?,
        sha512: String?,
        size: Int?
    ) async throws -> DownloadResult {
        var lastError: Error?
        for url in urls {
            do {
                return try await downloader.download(
                    DownloadRequest(
                        title: title,
                        subtitle: subtitle,
                        category: .modpack,
                        url: url,
                        destinationURL: destinationURL,
                        expectedSHA1: sha1,
                        expectedSHA512: sha512,
                        expectedSize: size
                    )
                )
            } catch {
                lastError = error
            }
        }
        throw lastError ?? ModpackError.archiveOperationFailed(path: destinationURL.path, reason: "No valid download mirrors available.")
    }

    private func mergeManagedFiles(
        downloaded: [ModpackManagedFile],
        overrides: [ModpackManagedFile]
    ) -> [ModpackManagedFile] {
        var byPath: [String: ModpackManagedFile] = [:]
        for item in downloaded {
            byPath[item.relativePath] = item
        }
        for item in overrides {
            byPath[item.relativePath] = item
        }
        return byPath.values.sorted { $0.relativePath < $1.relativePath }
    }

    private func resolveUniqueInstanceName(
        requested: String?,
        fallback: String,
        existing: [MinecraftInstance]
    ) -> String {
        let baseRaw = (requested?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap {
            $0.isEmpty ? nil : $0
        } ?? fallback.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = baseRaw.isEmpty ? "Imported Modpack" : baseRaw

        var candidate = base
        var suffix = 2
        while existing.contains(where: { $0.name.compare(candidate, options: .caseInsensitive) == .orderedSame }) {
            candidate = "\(base) (\(suffix))"
            suffix += 1
        }
        return candidate
    }
}
