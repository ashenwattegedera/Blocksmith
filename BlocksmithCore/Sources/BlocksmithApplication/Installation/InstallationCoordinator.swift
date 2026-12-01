import Foundation
import BlocksmithDomain

/// Coordinates the 7-stage Minecraft installation pipeline with atomic staging and crash recovery.
public final class InstallationCoordinator: InstallationCoordinating, Sendable {
    private let versionResolver: MinecraftVersionResolving
    private let downloader: Downloading
    private let instanceRepository: InstanceRepository
    private let settingsRepository: SettingsRepository
    private let artifactPaths: ArtifactPathResolving
    private let stagingManager: StagingManaging
    private let loaderRegistry: ModLoaderRegistry?
    private let logger: AppLogging

    public init(
        versionResolver: MinecraftVersionResolving,
        downloader: Downloading,
        instanceRepository: InstanceRepository,
        settingsRepository: SettingsRepository,
        artifactPaths: ArtifactPathResolving,
        stagingManager: StagingManaging,
        loaderRegistry: ModLoaderRegistry? = nil,
        logger: AppLogging
    ) {
        self.versionResolver = versionResolver
        self.downloader = downloader
        self.instanceRepository = instanceRepository
        self.settingsRepository = settingsRepository
        self.artifactPaths = artifactPaths
        self.stagingManager = stagingManager
        self.loaderRegistry = loaderRegistry
        self.logger = logger
    }

    nonisolated public func install(
        instance: MinecraftInstance,
        in environment: EvaluationEnvironment = .macOSAppleSilicon,
        forceRefreshMetadata: Bool = false
    ) -> AsyncThrowingStream<InstallationProgressEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                let operationID = UUID()
                do {
                    let resolved = try await executePipeline(
                        instance: instance,
                        environment: environment,
                        forceRefreshMetadata: forceRefreshMetadata,
                        operationID: operationID,
                        emit: { event in
                            continuation.yield(event)
                        }
                    )
                    await stagingManager.cleanupStagingDirectory(operationID: operationID)
                    continuation.yield(
                        InstallationProgressEvent(
                            instanceID: instance.id,
                            stage: .completed,
                            completedFiles: resolved.totalFiles,
                            totalFiles: resolved.totalFiles,
                            resolvedVersion: resolved.profile
                        )
                    )
                    continuation.finish()
                } catch is CancellationError {
                    await stagingManager.cleanupStagingDirectory(operationID: operationID)
                    continuation.finish(throwing: DownloadError.cancelled)
                } catch {
                    await stagingManager.cleanupStagingDirectory(operationID: operationID)
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    public func installAndWait(
        instance: MinecraftInstance,
        in environment: EvaluationEnvironment = .macOSAppleSilicon,
        forceRefreshMetadata: Bool = false
    ) async throws -> ResolvedMinecraftVersion {
        var resolvedProfile: ResolvedMinecraftVersion?
        for try await event in install(
            instance: instance,
            in: environment,
            forceRefreshMetadata: forceRefreshMetadata
        ) {
            if let profile = event.resolvedVersion {
                resolvedProfile = profile
            }
        }

        guard let resolvedProfile else {
            throw MinecraftError.invalidMetadata(
                versionID: instance.gameVersion,
                reason: "Installation finished without a resolved version profile."
            )
        }
        return resolvedProfile
    }

    @discardableResult
    public func performStartupMaintenance() async -> Int {
        await stagingManager.cleanupOrphanedStagingDirectories()
    }

    private func executePipeline(
        instance: MinecraftInstance,
        environment: EvaluationEnvironment,
        forceRefreshMetadata: Bool,
        operationID: UUID,
        emit: @Sendable (InstallationProgressEvent) -> Void
    ) async throws -> (profile: ResolvedMinecraftVersion, totalFiles: Int) {
        try instance.validate()
        let stagingDir = try await stagingManager.createStagingDirectory(operationID: operationID)

        // Stage 1: Resolve Version
        try Task.checkCancellation()
        emit(InstallationProgressEvent(instanceID: instance.id, stage: .resolvingVersion))
        let manifest = try await versionResolver.listAvailableVersions(forceRefresh: forceRefreshMetadata)
        guard manifest.version(id: instance.gameVersion) != nil else {
            throw MinecraftError.versionNotFound(instance.gameVersion)
        }

        // Stage 2: Resolve Loader & Inheritance
        try Task.checkCancellation()
        emit(InstallationProgressEvent(instanceID: instance.id, stage: .resolvingInheritance))
        let preparedLoader: LoaderPreparedInstallation?
        let loaderAdapter: (any ModLoaderInstalling)?
        let resolved: ResolvedMinecraftVersion

        if let loader = instance.loader, loader.isModded {
            let trimmedLoaderVersion = loader.version.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedLoaderVersion.isEmpty else {
                throw LoaderError.missingLoaderVersion(loader.type)
            }
            let adapter = try (loaderRegistry ?? ModLoaderRegistry()).installer(for: loader.type)
            let prepared = try await adapter.prepareInstallation(
                for: instance.gameVersion,
                loaderVersion: trimmedLoaderVersion,
                stagingDirectoryURL: stagingDir,
                forceRefresh: forceRefreshMetadata
            )
            preparedLoader = prepared
            loaderAdapter = adapter
            if let childProfile = prepared.childMetadata {
                resolved = try await versionResolver.resolveProfile(
                    childProfile,
                    in: environment,
                    forceRefresh: forceRefreshMetadata
                )
            } else {
                resolved = try await versionResolver.resolveVersion(
                    id: instance.gameVersion,
                    in: environment,
                    forceRefresh: forceRefreshMetadata
                )
            }
        } else {
            preparedLoader = nil
            loaderAdapter = nil
            resolved = try await versionResolver.resolveVersion(
                id: instance.gameVersion,
                in: environment,
                forceRefresh: forceRefreshMetadata
            )
        }

        // Stage 3: Resolve Libraries, Natives & Assets
        try Task.checkCancellation()
        emit(InstallationProgressEvent(instanceID: instance.id, stage: .resolvingDependencies))
        let assetIndex = try await versionResolver.fetchAssetIndex(for: resolved)
        let requests = buildDownloadRequests(
            resolved: resolved,
            extraLibraries: preparedLoader?.extraLibraries ?? [],
            assetIndex: assetIndex
        )

        // Stages 4 & 5: Download & Verify Integrity
        if !requests.isEmpty {
            let settings = try await settingsRepository.loadSettings()
            let totalCount = requests.count
            emit(
                InstallationProgressEvent(
                    instanceID: instance.id,
                    stage: .downloadingArtifacts,
                    completedFiles: 0,
                    totalFiles: totalCount
                )
            )

            for try await batchEvent in downloader.downloadBatch(
                requests,
                maxConcurrent: settings.maxConcurrentDownloads
            ) {
                let stage: InstallationStage = if case .verifying = batchEvent.state {
                    .verifyingIntegrity
                } else {
                    .downloadingArtifacts
                }
                emit(
                    InstallationProgressEvent(
                        instanceID: instance.id,
                        stage: stage,
                        completedFiles: batchEvent.completedCount,
                        totalFiles: batchEvent.totalCount,
                        currentFileEvent: batchEvent
                    )
                )
            }
        }

        // Stage 6: Prepare Instance Directories & Finalize Loader Processors
        try Task.checkCancellation()
        emit(
            InstallationProgressEvent(
                instanceID: instance.id,
                stage: .preparingInstance,
                completedFiles: requests.count,
                totalFiles: requests.count
            )
        )
        if let preparedLoader, let loaderAdapter {
            try await loaderAdapter.finalizeInstallation(
                preparedLoader,
                clientJARURL: artifactPaths.clientJARURL(versionID: resolved.baseGameVersionID),
                librariesRootURL: artifactPaths.librariesDirectoryURL(),
                stagingDirectoryURL: stagingDir
            )
        }
        try await instanceRepository.saveInstance(instance)

        // Stage 7: Commit Staged Metadata
        try Task.checkCancellation()
        emit(
            InstallationProgressEvent(
                instanceID: instance.id,
                stage: .committingInstallation,
                completedFiles: requests.count,
                totalFiles: requests.count
            )
        )
        if let childProfile = preparedLoader?.childMetadata {
            try await stagingManager.commitLoaderProfile(childProfile, for: instance.id, operationID: operationID)
        }
        let snapshot = ResolvedMinecraftVersionSnapshot(from: resolved)
        try await stagingManager.commitResolvedProfile(snapshot, for: instance.id, operationID: operationID)
        logger.info(
            "Completed installation for instance \(instance.id.uuidString) (\(resolved.id), \(requests.count) artifacts)",
            category: .instances
        )

        return (resolved, requests.count)
    }

    private func buildDownloadRequests(
        resolved: ResolvedMinecraftVersion,
        extraLibraries: [ResolvedLibrary],
        assetIndex: AssetIndex?
    ) -> [DownloadRequest] {
        var requests: [DownloadRequest] = []

        if let clientDownload = resolved.clientDownload {
            let baseVersion = resolved.baseGameVersionID
            requests.append(
                DownloadRequest(
                    title: "\(baseVersion).jar",
                    subtitle: "Minecraft Client",
                    category: .client,
                    url: clientDownload.url,
                    destinationURL: artifactPaths.clientJARURL(versionID: baseVersion),
                    expectedSHA1: clientDownload.sha1,
                    expectedSize: clientDownload.size
                )
            )
        }

        var seenLibraryPaths = Set<String>()
        for library in resolved.libraries + extraLibraries {
            guard !library.isLocallyGenerated,
                  seenLibraryPaths.insert(library.relativePath).inserted
            else {
                continue
            }
            requests.append(
                DownloadRequest(
                    title: "\(library.coordinate.artifact)-\(library.coordinate.version).\(library.coordinate.packaging)",
                    subtitle: library.isNative ? "Native Library" : library.coordinate.group,
                    category: library.isNative ? .native : .library,
                    url: library.downloadURL,
                    destinationURL: artifactPaths.libraryURL(relativePath: library.relativePath),
                    expectedSHA1: library.sha1,
                    expectedSize: library.size
                )
            )
        }

        if let assetIndex {
            for (assetName, object) in assetIndex.objects.sorted(by: { $0.key < $1.key }) {
                requests.append(
                    DownloadRequest(
                        title: assetName,
                        subtitle: "Minecraft Asset",
                        category: .asset,
                        url: object.downloadURL(),
                        destinationURL: artifactPaths.assetObjectURL(relativeObjectPath: object.relativeObjectPath),
                        expectedSHA1: object.hash,
                        expectedSize: object.size
                    )
                )
            }
        }

        return requests
    }
}
