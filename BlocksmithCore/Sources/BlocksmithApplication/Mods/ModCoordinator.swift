import Foundation
import BlocksmithDomain

/// Coordinates mod, resource pack, and shader pack workflows via `ModProviding`,
/// `ModDependencyResolver`, `Downloading`, and `InstanceContentRepository`.
public final class ModCoordinator: ModCoordinating, Sendable {
    private let providerRegistry: ModProviderRegistry
    private let contentRepository: InstanceContentRepository
    private let downloader: Downloading
    private let logger: AppLogging

    public init(
        providerRegistry: ModProviderRegistry,
        contentRepository: InstanceContentRepository,
        downloader: Downloading,
        logger: AppLogging
    ) {
        self.providerRegistry = providerRegistry
        self.contentRepository = contentRepository
        self.downloader = downloader
        self.logger = logger
    }

    public func isProviderConfigured(_ provider: ModProviderType) -> Bool {
        guard let adapter = try? providerRegistry.provider(for: provider) else {
            return false
        }
        return adapter.isConfigured
    }

    public func search(_ query: ModSearchQuery) async throws -> [ModSearchResult] {
        let provider = try providerRegistry.provider(for: query.provider)
        return try await provider.search(query)
    }

    public func compatibleVersions(
        for project: ModSearchResult,
        instance: MinecraftInstance
    ) async throws -> [ModProjectVersion] {
        let provider = try providerRegistry.provider(for: project.provider)
        return try await provider.compatibleVersions(
            projectID: project.projectID,
            kind: project.kind,
            gameVersion: instance.gameVersion,
            loader: instance.loader?.type
        )
    }

    public func listInstalledContent(
        for instance: MinecraftInstance,
        kind: ContentKind
    ) async throws -> [InstalledContentItem] {
        try await contentRepository.listInstalledContent(for: instance, kind: kind)
    }

    public func install(
        project: ModSearchResult,
        version: ModProjectVersion? = nil,
        into instance: MinecraftInstance
    ) async throws -> [InstalledContentItem] {
        let provider = try providerRegistry.provider(for: project.provider)

        let rootVersion: ModProjectVersion
        if let version {
            rootVersion = version
        } else {
            let candidates = try await provider.compatibleVersions(
                projectID: project.projectID,
                kind: project.kind,
                gameVersion: instance.gameVersion,
                loader: instance.loader?.type
            )
            guard let chosen = candidates.first else {
                throw ModError.noCompatibleVersion(
                    projectName: project.title,
                    gameVersion: instance.gameVersion,
                    loader: project.kind == .mod ? instance.loader?.type.displayName : nil
                )
            }
            rootVersion = chosen
        }

        let existingItems = try await contentRepository.listInstalledContent(for: instance, kind: project.kind)
        let installedProjectIDs = Set(existingItems.compactMap { $0.record?.projectID })

        let installGraph = try await ModDependencyResolver.resolveRequiredGraph(
            rootVersion: rootVersion,
            installedProjectIDs: installedProjectIDs
        ) { depProjectID, depVersionID in
            if let depVersionID, !depVersionID.isEmpty {
                return try await provider.version(id: depVersionID, projectID: depProjectID)
            }
            let depCandidates = try await provider.compatibleVersions(
                projectID: depProjectID,
                kind: project.kind,
                gameVersion: instance.gameVersion,
                loader: instance.loader?.type
            )
            guard let depChosen = depCandidates.first else {
                throw ModError.noCompatibleVersion(
                    projectName: depProjectID,
                    gameVersion: instance.gameVersion,
                    loader: project.kind == .mod ? instance.loader?.type.displayName : nil
                )
            }
            return depChosen
        }

        var manifest = try await contentRepository.loadManifest(for: instance.id)
        let contentDir = contentRepository.contentDirectoryURL(for: instance, kind: project.kind)

        for entry in installGraph {
            let entryTitle = entry.projectID == project.projectID ? project.title : entry.name
            guard let file = entry.primaryFile else {
                throw ModError.invalidMetadata(provider: project.provider, reason: "Version \(entry.versionNumber) has no downloadable files.")
            }
            guard let downloadURL = file.url else {
                throw ModError.externalDownloadRequired(
                    projectName: entryTitle,
                    url: entry.projectID == project.projectID ? project.webURL : nil
                )
            }

            let validFilename = try ContentFilenameValidator.validate(file.filename)
            let baseFilename = ContentFilenameValidator.baseFilename(from: validFilename)
            let destinationURL = contentDir.appendingPathComponent(baseFilename, isDirectory: false)

            logger.info("Downloading \(project.kind.singularName) \"\(entryTitle)\" (\(validFilename))", category: .mods)
            _ = try await downloader.download(
                DownloadRequest(
                    title: validFilename,
                    subtitle: "\(project.provider.displayName) \(project.kind.singularName)",
                    category: project.kind.downloadCategory,
                    url: downloadURL,
                    destinationURL: destinationURL,
                    expectedSHA1: file.sha1,
                    expectedSHA512: file.sha512,
                    expectedSize: file.size
                )
            )

            let record = InstalledContentRecord(
                kind: project.kind,
                baseFilename: baseFilename,
                provider: project.provider,
                projectID: entry.projectID,
                projectName: entryTitle,
                versionID: entry.id,
                versionNumber: entry.versionNumber,
                sha1: file.sha1,
                sha512: file.sha512
            )
            manifest.items.removeAll { $0.kind == project.kind && $0.baseFilename == baseFilename }
            manifest.items.append(record)
        }

        try await contentRepository.saveManifest(manifest, for: instance.id)
        return try await contentRepository.listInstalledContent(for: instance, kind: project.kind)
    }

    public func toggleEnabled(
        _ item: InstalledContentItem,
        enabled: Bool,
        in instance: MinecraftInstance
    ) async throws -> InstalledContentItem {
        try await contentRepository.setEnabled(enabled, filename: item.filename, kind: item.kind, for: instance)
    }

    public func remove(
        _ item: InstalledContentItem,
        from instance: MinecraftInstance
    ) async throws {
        try await contentRepository.removeContent(filename: item.filename, kind: item.kind, for: instance)
    }

    public func checkForUpdates(
        for instance: MinecraftInstance,
        kind: ContentKind
    ) async throws -> [InstalledContentItem] {
        let currentItems = try await contentRepository.listInstalledContent(for: instance, kind: kind)
        var result: [InstalledContentItem] = []
        result.reserveCapacity(currentItems.count)

        for var item in currentItems {
            guard let record = item.record,
                  let provider = try? providerRegistry.provider(for: record.provider),
                  provider.isConfigured
            else {
                result.append(item)
                continue
            }

            if let versions = try? await provider.compatibleVersions(
                projectID: record.projectID,
                kind: kind,
                gameVersion: instance.gameVersion,
                loader: instance.loader?.type
            ),
               let latest = versions.first,
               latest.id != record.versionID {
                item.availableUpdate = latest
            }
            result.append(item)
        }

        return result
    }

    public func update(
        _ item: InstalledContentItem,
        to version: ModProjectVersion,
        in instance: MinecraftInstance
    ) async throws -> InstalledContentItem {
        guard let file = version.primaryFile else {
            throw ModError.invalidMetadata(provider: version.provider, reason: "Update version has no downloadable files.")
        }
        guard let downloadURL = file.url else {
            throw ModError.externalDownloadRequired(projectName: item.displayName, url: nil)
        }

        let validFilename = try ContentFilenameValidator.validate(file.filename)
        let newBaseFilename = ContentFilenameValidator.baseFilename(from: validFilename)
        let contentDir = contentRepository.contentDirectoryURL(for: instance, kind: item.kind)
        let destinationURL = contentDir.appendingPathComponent(newBaseFilename, isDirectory: false)

        logger.info("Updating \(item.displayName) to \(version.versionNumber)", category: .mods)
        _ = try await downloader.download(
            DownloadRequest(
                title: newBaseFilename,
                subtitle: "\(version.provider.displayName) Update",
                category: item.kind.downloadCategory,
                url: downloadURL,
                destinationURL: destinationURL,
                expectedSHA1: file.sha1,
                expectedSHA512: file.sha512,
                expectedSize: file.size
            )
        )

        if item.baseFilename != newBaseFilename {
            try await contentRepository.removeContent(filename: item.filename, kind: item.kind, for: instance)
        }

        var manifest = try await contentRepository.loadManifest(for: instance.id)
        let updatedRecord = InstalledContentRecord(
            kind: item.kind,
            baseFilename: newBaseFilename,
            provider: version.provider,
            projectID: version.projectID,
            projectName: item.record?.projectName ?? item.displayName,
            versionID: version.id,
            versionNumber: version.versionNumber,
            sha1: file.sha1,
            sha512: file.sha512
        )
        manifest.items.removeAll { $0.kind == item.kind && ($0.baseFilename == item.baseFilename || $0.baseFilename == newBaseFilename) }
        manifest.items.append(updatedRecord)
        try await contentRepository.saveManifest(manifest, for: instance.id)

        if !item.isEnabled {
            return try await contentRepository.setEnabled(false, filename: newBaseFilename, kind: item.kind, for: instance)
        }

        let refreshed = try await contentRepository.listInstalledContent(for: instance, kind: item.kind)
        if let found = refreshed.first(where: { $0.baseFilename == newBaseFilename }) {
            return found
        }
        throw ModError.itemNotFound(newBaseFilename)
    }
}
