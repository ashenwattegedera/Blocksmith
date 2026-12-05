import Foundation
import BlocksmithDomain

/// Coordinates instance lifecycle operations across repositories and global settings.
public final class InstanceCoordinator: InstanceCoordinating, Sendable {
    private let repository: InstanceRepository
    private let settingsRepository: SettingsRepository
    private let runningProcessChecker: (any RunningProcessChecking)?
    private let archiver: (any InstanceArchiving)?
    private let versionResolver: (any MinecraftVersionResolving)?
    private let logger: AppLogging

    /// Creates an `InstanceCoordinator`.
    public init(
        repository: InstanceRepository,
        settingsRepository: SettingsRepository,
        runningProcessChecker: (any RunningProcessChecking)? = nil,
        archiver: (any InstanceArchiving)? = nil,
        versionResolver: (any MinecraftVersionResolving)? = nil,
        logger: AppLogging
    ) {
        self.repository = repository
        self.settingsRepository = settingsRepository
        self.runningProcessChecker = runningProcessChecker
        self.archiver = archiver
        self.versionResolver = versionResolver
        self.logger = logger
    }

    public func listInstances() async throws -> [MinecraftInstance] {
        let instances = try await repository.listInstances()
        return instances.sorted { lhs, rhs in
            let lhsPlayed = lhs.lastPlayedAt ?? .distantPast
            let rhsPlayed = rhs.lastPlayedAt ?? .distantPast
            if lhsPlayed != rhsPlayed {
                return lhsPlayed > rhsPlayed
            }
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt > rhs.createdAt
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    public func loadInstance(id: UUID) async throws -> MinecraftInstance {
        try await repository.loadInstance(id: id)
    }

    public func createInstance(_ request: CreateInstanceRequest) async throws -> MinecraftInstance {
        let trimmedName = request.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedVersion = request.gameVersion.trimmingCharacters(in: .whitespacesAndNewlines)

        let existing = try await repository.listInstances()
        if existing.contains(where: { $0.name.compare(trimmedName, options: .caseInsensitive) == .orderedSame }) {
            throw InstanceError.duplicateName(trimmedName)
        }

        let settings = try await settingsRepository.loadSettings()
        let instance = MinecraftInstance(
            name: trimmedName,
            gameVersion: trimmedVersion,
            loader: request.loader,
            javaPath: request.javaPath,
            minimumMemoryMB: request.minimumMemoryMB ?? settings.defaultMinimumMemoryMB,
            maximumMemoryMB: request.maximumMemoryMB ?? settings.defaultMaximumMemoryMB,
            iconName: request.iconName
        )

        try instance.validate()
        try await repository.saveInstance(instance)
        logger.info("Created instance \(instance.id.uuidString) (\(instance.gameVersion))", category: .instances)
        return instance
    }

    public func updateInstance(_ instance: MinecraftInstance) async throws -> MinecraftInstance {
        var sanitized = instance
        sanitized.name = instance.name.trimmingCharacters(in: .whitespacesAndNewlines)
        sanitized.gameVersion = instance.gameVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        try sanitized.validate()

        let existing = try await repository.listInstances()
        guard existing.contains(where: { $0.id == sanitized.id }) else {
            throw InstanceError.notFound(sanitized.id)
        }

        if existing.contains(where: {
            $0.id != sanitized.id &&
            $0.name.compare(sanitized.name, options: .caseInsensitive) == .orderedSame
        }) {
            throw InstanceError.duplicateName(sanitized.name)
        }

        try await repository.saveInstance(sanitized)
        logger.info("Updated instance \(sanitized.id.uuidString)", category: .instances)
        return sanitized
    }

    public func cloneInstance(id: UUID, newName: String? = nil) async throws -> MinecraftInstance {
        if await runningProcessChecker?.isRunning(instanceID: id) == true {
            throw InstanceError.instanceCurrentlyRunning(id)
        }

        let source = try await repository.loadInstance(id: id)
        let existing = try await repository.listInstances()
        let resolvedName = try resolveCloneName(
            requested: newName,
            sourceName: source.name,
            existing: existing
        )

        let cloned = MinecraftInstance(
            schemaVersion: MinecraftInstance.currentSchemaVersion,
            id: UUID(),
            name: resolvedName,
            gameVersion: source.gameVersion,
            loader: source.loader,
            javaPath: source.javaPath,
            minimumMemoryMB: source.minimumMemoryMB,
            maximumMemoryMB: source.maximumMemoryMB,
            jvmArguments: source.jvmArguments,
            gameArguments: source.gameArguments,
            relativeGameDirectory: source.relativeGameDirectory,
            iconName: source.iconName,
            modpack: source.modpack,
            createdAt: Date(),
            lastPlayedAt: nil
        )
        try cloned.validate()
        try await repository.cloneInstance(sourceID: id, clonedInstance: cloned)
        logger.info("Cloned instance \(id.uuidString) -> \(cloned.id.uuidString) (\(cloned.name))", category: .instances)
        return cloned
    }

    public func exportInstance(
        id: UUID,
        to destinationURL: URL,
        options: InstanceExportOptions = InstanceExportOptions()
    ) async throws -> URL {
        if await runningProcessChecker?.isRunning(instanceID: id) == true {
            throw InstanceError.instanceCurrentlyRunning(id)
        }
        guard let archiver else {
            throw InstanceError.archiveOperationFailed(
                path: destinationURL.path,
                reason: "Instance archiver is not configured."
            )
        }

        let instance = try await repository.loadInstance(id: id)
        return try await archiver.exportInstance(instance, to: destinationURL, options: options)
    }

    public func importInstance(
        from archiveURL: URL,
        nameOverride: String? = nil
    ) async throws -> MinecraftInstance {
        guard let archiver else {
            throw InstanceError.archiveOperationFailed(
                path: archiveURL.path,
                reason: "Instance archiver is not configured."
            )
        }

        let existing = try await repository.listInstances()
        if let explicitName = nameOverride?.trimmingCharacters(in: .whitespacesAndNewlines),
           !explicitName.isEmpty {
            if existing.contains(where: { $0.name.compare(explicitName, options: .caseInsensitive) == .orderedSame }) {
                throw InstanceError.duplicateName(explicitName)
            }
            return try await archiver.importInstance(from: archiveURL, resolvedName: explicitName)
        }

        var imported = try await archiver.importInstance(from: archiveURL, resolvedName: nil)
        if existing.contains(where: { $0.name.compare(imported.name, options: .caseInsensitive) == .orderedSame }) {
            let uniqueName = deduplicatedName(
                base: "\(imported.name) (Imported)",
                numberedPrefix: "\(imported.name) (Imported ",
                numberedSuffix: ")",
                existing: existing
            )
            imported.name = uniqueName
            try await repository.saveInstance(imported)
        }
        return imported
    }

    public func availableMinecraftVersions(forceRefresh: Bool = false) async throws -> [VersionManifest.Summary] {
        guard let versionResolver else {
            return []
        }
        let manifest = try await versionResolver.listAvailableVersions(forceRefresh: forceRefresh)
        return manifest.versions
    }

    public func deleteInstance(id: UUID) async throws {
        if await runningProcessChecker?.isRunning(instanceID: id) == true {
            throw InstanceError.instanceCurrentlyRunning(id)
        }
        try await repository.deleteInstance(id: id)
        logger.info("Deleted instance \(id.uuidString)", category: .instances)
    }

    public func gameDirectoryURL(for instance: MinecraftInstance) -> URL {
        repository.gameDirectoryURL(for: instance)
    }

    private func resolveCloneName(
        requested: String?,
        sourceName: String,
        existing: [MinecraftInstance]
    ) throws -> String {
        if let requested = requested?.trimmingCharacters(in: .whitespacesAndNewlines),
           !requested.isEmpty {
            if existing.contains(where: { $0.name.compare(requested, options: .caseInsensitive) == .orderedSame }) {
                throw InstanceError.duplicateName(requested)
            }
            return requested
        }

        return deduplicatedName(
            base: "\(sourceName) Copy",
            numberedPrefix: "\(sourceName) Copy (",
            numberedSuffix: ")",
            existing: existing
        )
    }

    private func deduplicatedName(
        base: String,
        numberedPrefix: String,
        numberedSuffix: String,
        existing: [MinecraftInstance]
    ) -> String {
        var candidate = base
        var suffix = 2
        while existing.contains(where: { $0.name.compare(candidate, options: .caseInsensitive) == .orderedSame }) {
            candidate = "\(numberedPrefix)\(suffix)\(numberedSuffix)"
            suffix += 1
        }
        return candidate
    }
}
