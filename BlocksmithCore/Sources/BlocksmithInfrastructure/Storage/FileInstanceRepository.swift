import Foundation
import BlocksmithDomain

/// Filesystem-backed `InstanceRepository` persisting `instance.json` atomically per instance.
public actor FileInstanceRepository: InstanceRepository {
    private static let minecraftSubdirectories = [
        "mods",
        "config",
        "saves",
        "resourcepacks",
        "shaderpacks",
    ]

    private let paths: StoragePaths
    private let store = AtomicJSONFileStore()

    /// Creates a repository backed by `paths`.
    public init(paths: StoragePaths) {
        self.paths = paths
    }

    nonisolated public func gameDirectoryURL(for instance: MinecraftInstance) -> URL {
        paths.gameDirectoryURL(for: instance)
    }

    public func listInstances() async throws -> [MinecraftInstance] {
        let fileManager = FileManager.default
        let instancesDir = paths.instancesDirectory
        guard fileManager.fileExists(atPath: instancesDir.path) else {
            return []
        }

        let candidateDirectories: [URL]
        do {
            candidateDirectories = try fileManager.contentsOfDirectory(
                at: instancesDir,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
        } catch {
            throw StorageError.ioFailure(path: instancesDir.path, reason: error.localizedDescription)
        }

        var loaded: [MinecraftInstance] = []
        for directory in candidateDirectories {
            let values = try? directory.resourceValues(forKeys: [.isDirectoryKey])
            guard values?.isDirectory == true else { continue }

            let configURL = directory.appendingPathComponent("instance.json", isDirectory: false)
            guard fileManager.fileExists(atPath: configURL.path) else { continue }

            let instance = try store.read(
                MinecraftInstance.self,
                from: configURL,
                maxSchemaVersion: MinecraftInstance.currentSchemaVersion
            )
            loaded.append(instance)
        }
        return loaded
    }

    public func loadInstance(id: UUID) async throws -> MinecraftInstance {
        let configURL = paths.instanceConfigURL(for: id)
        guard FileManager.default.fileExists(atPath: configURL.path) else {
            throw InstanceError.notFound(id)
        }

        return try store.read(
            MinecraftInstance.self,
            from: configURL,
            maxSchemaVersion: MinecraftInstance.currentSchemaVersion
        )
    }

    public func saveInstance(_ instance: MinecraftInstance) async throws {
        try instance.validate()

        let fileManager = FileManager.default
        let instanceDir = paths.instanceDirectory(for: instance.id)
        let metadataDir = paths.instanceMetadataDirectory(for: instance.id)
        let logsDir = paths.instanceLogsDirectory(for: instance.id)
        let gameDir = paths.gameDirectoryURL(for: instance)

        do {
            try fileManager.createDirectory(at: instanceDir, withIntermediateDirectories: true)
            try fileManager.createDirectory(at: metadataDir, withIntermediateDirectories: true)
            try fileManager.createDirectory(at: logsDir, withIntermediateDirectories: true)
            try fileManager.createDirectory(at: gameDir, withIntermediateDirectories: true)

            for subdirectory in Self.minecraftSubdirectories {
                let target = gameDir.appendingPathComponent(subdirectory, isDirectory: true)
                try fileManager.createDirectory(at: target, withIntermediateDirectories: true)
            }
        } catch {
            throw StorageError.ioFailure(path: instanceDir.path, reason: error.localizedDescription)
        }

        let configURL = paths.instanceConfigURL(for: instance.id)
        try store.write(instance, to: configURL, fileManager: fileManager)
    }

    public func cloneInstance(sourceID: UUID, clonedInstance: MinecraftInstance) async throws {
        let source = try await loadInstance(id: sourceID)
        try clonedInstance.validate()

        let fileManager = FileManager.default
        let targetInstanceDir = paths.instanceDirectory(for: clonedInstance.id)
        let targetMetadataDir = paths.instanceMetadataDirectory(for: clonedInstance.id)
        let targetLogsDir = paths.instanceLogsDirectory(for: clonedInstance.id)
        let targetGameDir = paths.gameDirectoryURL(for: clonedInstance)
        let sourceGameDir = paths.gameDirectoryURL(for: source)
        let sourceMetadataDir = paths.instanceMetadataDirectory(for: source.id)

        do {
            try fileManager.createDirectory(at: targetInstanceDir, withIntermediateDirectories: true)
            try fileManager.createDirectory(at: targetMetadataDir, withIntermediateDirectories: true)
            try fileManager.createDirectory(at: targetLogsDir, withIntermediateDirectories: true)
            try fileManager.createDirectory(at: targetGameDir, withIntermediateDirectories: true)

            if fileManager.fileExists(atPath: sourceGameDir.path) {
                let entries = try fileManager.contentsOfDirectory(
                    at: sourceGameDir,
                    includingPropertiesForKeys: nil,
                    options: []
                )
                for entry in entries {
                    let name = entry.lastPathComponent
                    if name == "session.lock" || name == ".DS_Store" || name == "crash-reports" {
                        continue
                    }
                    let destination = targetGameDir.appendingPathComponent(name)
                    try fileManager.copyItem(at: entry, to: destination)
                }
            }

            let sourceResolvedProfile = sourceMetadataDir.appendingPathComponent("resolved_version.json", isDirectory: false)
            if fileManager.fileExists(atPath: sourceResolvedProfile.path) {
                let targetResolvedProfile = targetMetadataDir.appendingPathComponent("resolved_version.json", isDirectory: false)
                try fileManager.copyItem(at: sourceResolvedProfile, to: targetResolvedProfile)
            }

            for subdirectory in Self.minecraftSubdirectories {
                let target = targetGameDir.appendingPathComponent(subdirectory, isDirectory: true)
                try fileManager.createDirectory(at: target, withIntermediateDirectories: true)
            }

            let configURL = paths.instanceConfigURL(for: clonedInstance.id)
            try store.write(clonedInstance, to: configURL, fileManager: fileManager)
        } catch {
            try? fileManager.removeItem(at: targetInstanceDir)
            if let storageError = error as? StorageError {
                throw storageError
            }
            if let instanceError = error as? InstanceError {
                throw instanceError
            }
            throw StorageError.ioFailure(path: targetInstanceDir.path, reason: error.localizedDescription)
        }
    }

    public func deleteInstance(id: UUID) async throws {
        let fileManager = FileManager.default
        let instanceDir = paths.instanceDirectory(for: id)
        guard fileManager.fileExists(atPath: instanceDir.path) else {
            throw InstanceError.notFound(id)
        }

        do {
            try fileManager.removeItem(at: instanceDir)
        } catch {
            throw StorageError.ioFailure(path: instanceDir.path, reason: error.localizedDescription)
        }
    }
}
