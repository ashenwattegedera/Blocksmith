import Foundation

/// Safe staging, inspection, extraction, override application, and `.mrpack` export boundary.
public protocol ModpackArchiveHandling: Sendable {
    func createStagingDirectory(prefix: String) async throws -> URL
    func removeItem(at url: URL) async
    func inspectAndExtractArchive(
        at archiveURL: URL,
        into stagingDirectory: URL
    ) async throws -> ParsedModpackArchive
    func applyOverrides(
        from stagingDirectory: URL,
        overrideDirectories: [String],
        into gameDirectory: URL
    ) async throws -> [ModpackManagedFile]
    func removeManagedFiles(
        _ relativePaths: [String],
        from gameDirectory: URL
    ) async throws
    func exportMrpack(
        instance: MinecraftInstance,
        gameDirectory: URL,
        installedManifest: InstalledContentManifest,
        to destinationURL: URL
    ) async throws -> URL
}
