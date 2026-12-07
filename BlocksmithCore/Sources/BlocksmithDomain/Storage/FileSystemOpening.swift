import Foundation

/// Application-layer boundary for revealing directories or opening local files in macOS Finder / default apps.
public protocol FileSystemOpening: Sendable {
    func openDirectory(at url: URL) throws
    func openFile(at url: URL) throws
}
