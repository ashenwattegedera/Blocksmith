import Foundation

/// Exports and imports isolated portable instance archives (`.blocksmith.zip`).
public protocol InstanceArchiving: Sendable {
    /// Exports `instance` and its selected isolated game directories to `destinationURL`.
    func exportInstance(
        _ instance: MinecraftInstance,
        to destinationURL: URL,
        options: InstanceExportOptions
    ) async throws -> URL

    /// Safely validates and imports an instance archive from `archiveURL`.
    func importInstance(
        from archiveURL: URL,
        resolvedName: String?
    ) async throws -> MinecraftInstance
}
