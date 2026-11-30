import Foundation
import BlocksmithDomain

/// Resolves standard Blocksmith storage paths under Application Support (or an injected test root).
public struct StoragePaths: Sendable, Equatable {
    /// Root Blocksmith data directory.
    public let rootURL: URL

    /// Creates a `StoragePaths` resolver rooted at `rootURL`.
    public init(rootURL: URL) {
        self.rootURL = rootURL
    }

    /// Creates a `StoragePaths` resolver rooted at `~/Library/Application Support/Blocksmith/`.
    public static func defaultApplicationSupport(fileManager: FileManager = .default) -> StoragePaths {
        let baseURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return StoragePaths(rootURL: baseURL.appendingPathComponent("Blocksmith", isDirectory: true))
    }

    public var configDirectory: URL {
        rootURL.appendingPathComponent("config", isDirectory: true)
    }

    public var settingsFileURL: URL {
        configDirectory.appendingPathComponent("settings.json", isDirectory: false)
    }

    public var accountsFileURL: URL {
        configDirectory.appendingPathComponent("accounts.json", isDirectory: false)
    }

    public var instancesDirectory: URL {
        rootURL.appendingPathComponent("instances", isDirectory: true)
    }

    public var assetsDirectory: URL {
        rootURL.appendingPathComponent("assets", isDirectory: true)
    }

    public var assetIndexesDirectory: URL {
        assetsDirectory.appendingPathComponent("indexes", isDirectory: true)
    }

    public var assetObjectsDirectory: URL {
        assetsDirectory.appendingPathComponent("objects", isDirectory: true)
    }

    public var librariesDirectory: URL {
        rootURL.appendingPathComponent("libraries", isDirectory: true)
    }

    public var versionsDirectory: URL {
        rootURL.appendingPathComponent("versions", isDirectory: true)
    }

    public var cacheDirectory: URL {
        rootURL.appendingPathComponent("cache", isDirectory: true)
    }

    public var logsDirectory: URL {
        rootURL.appendingPathComponent("logs", isDirectory: true)
    }

    public var stagingDirectory: URL {
        rootURL.appendingPathComponent("staging", isDirectory: true)
    }

    public func instanceDirectory(for id: UUID) -> URL {
        instancesDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    public func instanceConfigURL(for id: UUID) -> URL {
        instanceDirectory(for: id).appendingPathComponent("instance.json", isDirectory: false)
    }

    public func instanceMetadataDirectory(for id: UUID) -> URL {
        instanceDirectory(for: id).appendingPathComponent("metadata", isDirectory: true)
    }

    public func instanceLogsDirectory(for id: UUID) -> URL {
        instanceDirectory(for: id).appendingPathComponent("logs", isDirectory: true)
    }

    /// Resolves the working game directory for `instance` inside its instance directory.
    public func gameDirectoryURL(for instance: MinecraftInstance) -> URL {
        let base = instanceDirectory(for: instance.id)
        let components = instance.relativeGameDirectory
            .split(separator: "/")
            .map(String.init)
        return components.reduce(base) { partial, segment in
            partial.appendingPathComponent(segment, isDirectory: true)
        }
    }
}
