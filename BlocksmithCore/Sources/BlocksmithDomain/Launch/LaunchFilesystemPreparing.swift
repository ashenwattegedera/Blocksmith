import Foundation

/// Filesystem preparation and existence checks needed by `LaunchCoordinator` without importing `FileManager`.
public protocol LaunchFilesystemPreparing: Sendable {
    var assetsRootURL: URL { get }
    var librariesRootURL: URL { get }
    func nativesDirectoryURL(for instanceID: UUID, versionID: String) -> URL
    func instanceLogsDirectoryURL(for instanceID: UUID) -> URL
    func fileExists(at url: URL) -> Bool
    func prepareLaunchDirectories(
        gameDirectoryURL: URL,
        nativesDirectoryURL: URL,
        logsDirectoryURL: URL
    ) async throws
}
