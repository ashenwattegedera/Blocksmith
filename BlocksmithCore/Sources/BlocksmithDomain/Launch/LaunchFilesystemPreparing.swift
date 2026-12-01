import Foundation

/// Legacy classifier native JAR descriptor to unpack into an instance's `natives/` directory.
public struct NativeLibraryExtractionItem: Sendable, Equatable {
    public let archiveURL: URL
    public let excludes: [String]

    public init(archiveURL: URL, excludes: [String] = []) {
        self.archiveURL = archiveURL.standardizedFileURL
        self.excludes = excludes
    }
}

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
    func extractNativeLibraries(
        _ archives: [NativeLibraryExtractionItem],
        into destinationURL: URL
    ) async throws
    func loadLoaderProfile(for instanceID: UUID) async throws -> MinecraftVersionMetadata?
}

public extension LaunchFilesystemPreparing {
    func extractNativeLibraries(
        _ archives: [NativeLibraryExtractionItem],
        into destinationURL: URL
    ) async throws {}

    func loadLoaderProfile(for instanceID: UUID) async throws -> MinecraftVersionMetadata? {
        nil
    }
}
