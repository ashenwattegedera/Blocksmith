import Foundation
import BlocksmithDomain

/// Coordinates instance lifecycle operations across repositories and global settings.
public final class InstanceCoordinator: InstanceCoordinating, Sendable {
    private let repository: InstanceRepository
    private let settingsRepository: SettingsRepository
    private let runningProcessChecker: (any RunningProcessChecking)?
    private let logger: AppLogging

    /// Creates an `InstanceCoordinator`.
    public init(
        repository: InstanceRepository,
        settingsRepository: SettingsRepository,
        runningProcessChecker: (any RunningProcessChecking)? = nil,
        logger: AppLogging
    ) {
        self.repository = repository
        self.settingsRepository = settingsRepository
        self.runningProcessChecker = runningProcessChecker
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

    public func deleteInstance(id: UUID) async throws {
        if await runningProcessChecker?.isRunning(instanceID: id) == true {
            throw LaunchError.instanceAlreadyRunning(id)
        }
        try await repository.deleteInstance(id: id)
        logger.info("Deleted instance \(id.uuidString)", category: .instances)
    }

    public func gameDirectoryURL(for instance: MinecraftInstance) -> URL {
        repository.gameDirectoryURL(for: instance)
    }
}
