import Foundation
import BlocksmithDomain

/// Local file-based `ModpackProvider` for user-supplied `.mrpack`, CurseForge `.zip`, and `.blocksmith.zip` archives.
public struct LocalArchiveModpackProvider: ModpackProvider, Sendable {
    public let providerType: ModpackProviderType = .localArchive
    public let isConfigured: Bool = true

    public init() {}

    public func search(query: String) async throws -> [Modpack] {
        []
    }

    public func getVersions(for modpack: Modpack) async throws -> [ModpackVersion] {
        []
    }

    public func download(_ version: ModpackVersion) async throws -> URL {
        guard let url = version.downloadURL, url.isFileURL,
              FileManager.default.fileExists(atPath: url.path) else {
            throw ModpackError.archiveOperationFailed(
                path: version.downloadURL?.path ?? version.filename,
                reason: "Local modpack archive file does not exist."
            )
        }
        return url
    }
}

/// Local file-based `ModpackProvider` for Prism Launcher and MultiMC exported archives.
public struct PrismMultiMCModpackProvider: ModpackProvider, Sendable {
    public let providerType: ModpackProviderType = .prismMultiMC
    public let isConfigured: Bool = true

    public init() {}

    public func search(query: String) async throws -> [Modpack] {
        []
    }

    public func getVersions(for modpack: Modpack) async throws -> [ModpackVersion] {
        []
    }

    public func download(_ version: ModpackVersion) async throws -> URL {
        guard let url = version.downloadURL, url.isFileURL,
              FileManager.default.fileExists(atPath: url.path) else {
            throw ModpackError.archiveOperationFailed(
                path: version.downloadURL?.path ?? version.filename,
                reason: "Prism / MultiMC archive file does not exist."
            )
        }
        return url
    }
}
