import Foundation
import BlocksmithDomain

/// Orchestrates pre-launch validation, Java runtime matching, classpath verification,
/// argument assembly, and supervised subprocess execution.
public final class LaunchCoordinator: LaunchCoordinating, Sendable {
    private let instanceRepository: InstanceRepository
    private let settingsRepository: SettingsRepository
    private let versionResolver: MinecraftVersionResolving
    private let javaResolver: JavaRuntimeResolving
    private let artifactPaths: ArtifactPathResolving
    private let launchFilesystem: LaunchFilesystemPreparing
    private let processManager: JavaProcessManaging
    private let activeAccountProvider: (any ActiveAccountProviding)?
    private let logger: AppLogging

    public init(
        instanceRepository: InstanceRepository,
        settingsRepository: SettingsRepository,
        versionResolver: MinecraftVersionResolving,
        javaResolver: JavaRuntimeResolving,
        artifactPaths: ArtifactPathResolving,
        launchFilesystem: LaunchFilesystemPreparing,
        processManager: JavaProcessManaging,
        activeAccountProvider: (any ActiveAccountProviding)? = nil,
        logger: AppLogging
    ) {
        self.instanceRepository = instanceRepository
        self.settingsRepository = settingsRepository
        self.versionResolver = versionResolver
        self.javaResolver = javaResolver
        self.artifactPaths = artifactPaths
        self.launchFilesystem = launchFilesystem
        self.processManager = processManager
        self.activeAccountProvider = activeAccountProvider
        self.logger = logger
    }

    public func launch(
        instanceID: UUID,
        player: LaunchPlayerProfile? = nil
    ) async throws -> AsyncStream<ProcessEvent> {
        if await processManager.isRunning(instanceID: instanceID) {
            throw LaunchError.instanceAlreadyRunning(instanceID)
        }

        var instance = try await instanceRepository.loadInstance(id: instanceID)
        try instance.validate()

        let effectivePlayer: LaunchPlayerProfile
        if let player {
            effectivePlayer = player
        } else if let authenticatedPlayer = try await activeAccountProvider?.activeLaunchPlayerProfile() {
            effectivePlayer = authenticatedPlayer
        } else {
            throw LaunchError.authenticationRequired
        }

        guard !effectivePlayer.playerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !effectivePlayer.uuid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !effectivePlayer.accessToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LaunchError.authenticationRequired
        }

        let resolvedVersion: ResolvedMinecraftVersion
        if let loader = instance.loader, loader.isModded {
            guard let loaderProfile = try await launchFilesystem.loadLoaderProfile(for: instance.id) else {
                throw LaunchError.missingLoaderProfile(loader: loader.type, version: loader.version)
            }
            resolvedVersion = try await versionResolver.resolveProfile(
                loaderProfile,
                in: .macOSAppleSilicon,
                forceRefresh: false
            )
        } else {
            resolvedVersion = try await versionResolver.resolveVersion(
                id: instance.gameVersion,
                in: .macOSAppleSilicon,
                forceRefresh: false
            )
        }

        let settings = try await settingsRepository.loadSettings()
        let overrideURL: URL? = instance.javaPath ?? settings.defaultJavaPath.map { URL(fileURLWithPath: $0) }
        let runtime = try await javaResolver.resolveRuntime(
            requiredMajorVersion: resolvedVersion.requiredJavaMajorVersion,
            overridePath: overrideURL
        )

        let gameDirectoryURL = instanceRepository.gameDirectoryURL(for: instance)
        let nativesDirectoryURL = launchFilesystem.nativesDirectoryURL(
            for: instance.id,
            versionID: resolvedVersion.id
        )
        let logsDirectoryURL = launchFilesystem.instanceLogsDirectoryURL(for: instance.id)

        try await launchFilesystem.prepareLaunchDirectories(
            gameDirectoryURL: gameDirectoryURL,
            nativesDirectoryURL: nativesDirectoryURL,
            logsDirectoryURL: logsDirectoryURL
        )

        let nativeExtractions = try collectNativeExtractions(for: resolvedVersion)
        if !nativeExtractions.isEmpty {
            try await launchFilesystem.extractNativeLibraries(nativeExtractions, into: nativesDirectoryURL)
        }

        let classpathEntries = try assembleClasspath(for: resolvedVersion)
        let context = LaunchContext(
            instance: instance,
            resolvedVersion: resolvedVersion,
            javaRuntime: runtime,
            player: effectivePlayer,
            gameDirectoryURL: gameDirectoryURL,
            assetsRootURL: launchFilesystem.assetsRootURL,
            librariesRootURL: launchFilesystem.librariesRootURL,
            nativesDirectoryURL: nativesDirectoryURL,
            classpathEntries: classpathEntries
        )
        let command = try LaunchArgumentBuilder.build(context: context)

        logger.info(
            "Launching \"\(instance.name)\" (\(resolvedVersion.id)) with Java \(runtime.versionString) (\(runtime.architecture.rawValue))",
            category: .launch
        )

        let eventStream = try await processManager.start(
            command: command,
            logDirectoryURL: logsDirectoryURL,
            retainedLogFiles: settings.retainedLogFilesPerInstance
        )

        // Record `lastPlayedAt` after spawn; failure here must not abort a live launch.
        instance.lastPlayedAt = Date()
        do {
            try await instanceRepository.saveInstance(instance)
        } catch {
            logger.warning(
                "Failed to update lastPlayedAt for \(instance.id.uuidString): \(error.localizedDescription)",
                category: .instances
            )
        }

        return eventStream
    }

    public func stop(instanceID: UUID, force: Bool) async throws {
        try await processManager.terminate(instanceID: instanceID, force: force)
    }

    public func isRunning(instanceID: UUID) async -> Bool {
        await processManager.isRunning(instanceID: instanceID)
    }

    public func runningInstances() async -> [RunningProcessInfo] {
        await processManager.runningInstances()
    }

    public func discoverJavaRuntimes() async throws -> [JavaRuntime] {
        try await javaResolver.discoverRuntimes()
    }

    public func inspectJavaRuntime(at executableURL: URL) async throws -> JavaRuntime {
        try await javaResolver.inspectRuntime(at: executableURL)
    }

    private func collectNativeExtractions(
        for resolvedVersion: ResolvedMinecraftVersion
    ) throws -> [NativeLibraryExtractionItem] {
        var items: [NativeLibraryExtractionItem] = []
        for library in resolvedVersion.libraries where library.requiresExtraction {
            let libraryURL = artifactPaths.libraryURL(relativePath: library.relativePath)
            guard launchFilesystem.fileExists(at: libraryURL) else {
                throw LaunchError.missingLibrary(path: libraryURL.path)
            }
            items.append(
                NativeLibraryExtractionItem(
                    archiveURL: libraryURL,
                    excludes: library.extractExcludes
                )
            )
        }
        return items
    }

    private func assembleClasspath(for resolvedVersion: ResolvedMinecraftVersion) throws -> [URL] {
        var entries: [URL] = []

        // Modern LWJGL native JARs (`requiresExtraction == false`) must remain on `-cp`
        // so LWJGL SharedLibraryLoader can locate `.dylib` resources inside them.
        for library in resolvedVersion.libraries where !library.requiresExtraction {
            let libraryURL = artifactPaths.libraryURL(relativePath: library.relativePath)
            guard launchFilesystem.fileExists(at: libraryURL) else {
                throw LaunchError.missingLibrary(path: libraryURL.path)
            }
            entries.append(libraryURL)
        }

        let clientJARURL = artifactPaths.clientJARURL(versionID: resolvedVersion.baseGameVersionID)
        guard launchFilesystem.fileExists(at: clientJARURL) else {
            throw LaunchError.missingClientJAR(path: clientJARURL.path)
        }
        entries.append(clientJARURL)

        return entries
    }
}
