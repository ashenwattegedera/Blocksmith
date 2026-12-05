import Foundation
import BlocksmithDomain

/// Manages per-instance `mods/`, `resourcepacks/`, `shaderpacks/` files and `installed_content.json`.
public actor FileInstanceContentRepository: InstanceContentRepository {
    private let paths: StoragePaths
    private let fileManager: FileManager
    private let jsonStore = AtomicJSONFileStore()

    public init(paths: StoragePaths, fileManager: FileManager = .default) {
        self.paths = paths
        self.fileManager = fileManager
    }

    nonisolated public func contentDirectoryURL(for instance: MinecraftInstance, kind: ContentKind) -> URL {
        paths.gameDirectoryURL(for: instance)
            .appendingPathComponent(kind.folderName, isDirectory: true)
    }

    public func listInstalledContent(
        for instance: MinecraftInstance,
        kind: ContentKind
    ) async throws -> [InstalledContentItem] {
        let directoryURL = contentDirectoryURL(for: instance, kind: kind)
        guard fileManager.fileExists(atPath: directoryURL.path) else {
            return []
        }

        let entryURLs: [URL]
        do {
            entryURLs = try fileManager.contentsOfDirectory(
                at: directoryURL,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            )
        } catch {
            throw StorageError.ioFailure(path: directoryURL.path, reason: error.localizedDescription)
        }

        let manifest = try await loadManifest(for: instance.id)
        let recordsByBase = Dictionary(
            manifest.items
                .filter { $0.kind == kind }
                .map { ($0.baseFilename, $0) },
            uniquingKeysWith: { _, latest in latest }
        )

        var items: [InstalledContentItem] = []
        for fileURL in entryURLs {
            let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values?.isRegularFile == true else { continue }

            let filename = fileURL.lastPathComponent
            guard matchesAllowedExtension(filename: filename, kind: kind) else {
                continue
            }

            let isEnabled = !ContentFilenameValidator.isDisabledFilename(filename)
            let baseFilename = ContentFilenameValidator.baseFilename(from: filename)
            let record = recordsByBase[baseFilename]
            let size = Int64(values?.fileSize ?? 0)

            items.append(
                InstalledContentItem(
                    kind: kind,
                    filename: filename,
                    isEnabled: isEnabled,
                    fileSizeBytes: size,
                    record: record
                )
            )
        }

        return items.sorted {
            $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
        }
    }

    public func setEnabled(
        _ enabled: Bool,
        filename: String,
        kind: ContentKind,
        for instance: MinecraftInstance
    ) async throws -> InstalledContentItem {
        let validatedSource = try ContentFilenameValidator.validate(filename)
        let targetFilename = try ContentFilenameValidator.toggledFilename(from: validatedSource, enabled: enabled)
        let directoryURL = contentDirectoryURL(for: instance, kind: kind)
        let sourceURL = directoryURL.appendingPathComponent(validatedSource, isDirectory: false)
        let targetURL = directoryURL.appendingPathComponent(targetFilename, isDirectory: false)

        guard fileManager.fileExists(atPath: sourceURL.path) else {
            throw ModError.itemNotFound(validatedSource)
        }

        if sourceURL.standardizedFileURL != targetURL.standardizedFileURL {
            do {
                if fileManager.fileExists(atPath: targetURL.path) {
                    _ = try fileManager.replaceItemAt(targetURL, withItemAt: sourceURL)
                } else {
                    try fileManager.moveItem(at: sourceURL, to: targetURL)
                }
            } catch {
                throw StorageError.ioFailure(path: targetURL.path, reason: error.localizedDescription)
            }
        }

        let fileSize = ((try? targetURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        let baseFilename = ContentFilenameValidator.baseFilename(from: targetFilename)
        let manifest = try await loadManifest(for: instance.id)
        let record = manifest.items.first { $0.kind == kind && $0.baseFilename == baseFilename }

        return InstalledContentItem(
            kind: kind,
            filename: targetFilename,
            isEnabled: enabled,
            fileSizeBytes: Int64(fileSize),
            record: record
        )
    }

    public func removeContent(
        filename: String,
        kind: ContentKind,
        for instance: MinecraftInstance
    ) async throws {
        let validated = try ContentFilenameValidator.validate(filename)
        let directoryURL = contentDirectoryURL(for: instance, kind: kind)
        let fileURL = directoryURL.appendingPathComponent(validated, isDirectory: false)

        if fileManager.fileExists(atPath: fileURL.path) {
            do {
                try fileManager.removeItem(at: fileURL)
            } catch {
                throw StorageError.ioFailure(path: fileURL.path, reason: error.localizedDescription)
            }
        }

        let baseFilename = ContentFilenameValidator.baseFilename(from: validated)
        var manifest = try await loadManifest(for: instance.id)
        manifest.items.removeAll { $0.kind == kind && $0.baseFilename == baseFilename }
        try await saveManifest(manifest, for: instance.id)
    }

    public func loadManifest(for instanceID: UUID) async throws -> InstalledContentManifest {
        let url = manifestURL(for: instanceID)
        guard fileManager.fileExists(atPath: url.path) else {
            return .empty
        }
        return try jsonStore.read(
            InstalledContentManifest.self,
            from: url,
            maxSchemaVersion: InstalledContentManifest.currentSchemaVersion
        )
    }

    public func saveManifest(_ manifest: InstalledContentManifest, for instanceID: UUID) async throws {
        let url = manifestURL(for: instanceID)
        if fileManager.fileExists(atPath: url.path) {
            _ = try jsonStore.read(
                InstalledContentManifest.self,
                from: url,
                maxSchemaVersion: InstalledContentManifest.currentSchemaVersion
            )
        }
        try jsonStore.write(manifest, to: url, fileManager: fileManager)
    }

    private func manifestURL(for instanceID: UUID) -> URL {
        paths.instanceMetadataDirectory(for: instanceID)
            .appendingPathComponent("installed_content.json", isDirectory: false)
    }

    private func matchesAllowedExtension(filename: String, kind: ContentKind) -> Bool {
        let base = ContentFilenameValidator.baseFilename(from: filename).lowercased()
        return kind.allowedExtensions.contains { ext in
            base.hasSuffix(".\(ext)")
        }
    }
}
