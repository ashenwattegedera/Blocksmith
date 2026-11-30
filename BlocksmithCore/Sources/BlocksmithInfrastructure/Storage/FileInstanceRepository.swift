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
