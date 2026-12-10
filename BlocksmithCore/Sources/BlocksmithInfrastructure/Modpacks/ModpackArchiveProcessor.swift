import Foundation
import BlocksmithDomain

/// Safe staging, Zip-slip/symlink inspection, extraction, override application, and `.mrpack` export
/// across Modrinth (`.mrpack`), CurseForge (`.zip`), Prism/MultiMC (`.zip`), and `.blocksmith.zip` archives.
public actor ModpackArchiveProcessor: ModpackArchiveHandling {
    private static let exportableSubdirectories = [
        "mods",
        "config",
        "resourcepacks",
        "shaderpacks",
    ]

    /// Download hosts permitted by the Modrinth `.mrpack` format specification.
    public static let modrinthAllowedDownloadHosts: Set<String> = [
        "cdn.modrinth.com",
        "github.com",
        "raw.githubusercontent.com",
        "gitlab.com",
    ]

    private let paths: StoragePaths
    private let subprocessRunner: SubprocessRunning
    private let logger: AppLogging
    private let zipExecutableURL: URL
    private let unzipExecutableURL: URL
    private let allowedDownloadHosts: Set<String>
    private let jsonStore = AtomicJSONFileStore()

    public init(
        paths: StoragePaths,
        subprocessRunner: SubprocessRunning = FoundationSubprocessRunner(),
        logger: AppLogging,
        zipExecutableURL: URL = URL(fileURLWithPath: "/usr/bin/zip"),
        unzipExecutableURL: URL = URL(fileURLWithPath: "/usr/bin/unzip"),
        allowedDownloadHosts: Set<String> = ModpackArchiveProcessor.modrinthAllowedDownloadHosts
    ) {
        self.paths = paths
        self.subprocessRunner = subprocessRunner
        self.logger = logger
        self.zipExecutableURL = zipExecutableURL
        self.unzipExecutableURL = unzipExecutableURL
        self.allowedDownloadHosts = Set(allowedDownloadHosts.map { $0.lowercased() })
    }

    public func createStagingDirectory(prefix: String) async throws -> URL {
        let dir = paths.stagingDirectory.appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        } catch {
            throw ModpackError.archiveOperationFailed(path: dir.path, reason: error.localizedDescription)
        }
    }

    public func removeItem(at url: URL) async {
        try? FileManager.default.removeItem(at: url)
    }

    public func inspectAndExtractArchive(
        at archiveURL: URL,
        into stagingDirectory: URL
    ) async throws -> ParsedModpackArchive {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: archiveURL.path) else {
            throw ModpackError.archiveOperationFailed(path: archiveURL.path, reason: "Archive file does not exist.")
        }

        try await validateArchiveSafety(at: archiveURL)

        try fileManager.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)
        let unzipResult = try await subprocessRunner.run(
            executableURL: unzipExecutableURL,
            arguments: ["-q", "-o", archiveURL.path, "-d", stagingDirectory.path],
            workingDirectoryURL: nil
        )
        guard unzipResult.exitCode == 0 else {
            let reason = [unzipResult.stderr, unzipResult.stdout]
                .joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw ModpackError.archiveOperationFailed(
                path: archiveURL.path,
                reason: reason.isEmpty ? "Failed to extract archive (exit \(unzipResult.exitCode))." : reason
            )
        }

        let (packageRoot, wrapperPrefix) = resolvePackageRoot(in: stagingDirectory, fileManager: fileManager)

        let mrpackIndexURL = packageRoot.appendingPathComponent("modrinth.index.json", isDirectory: false)
        if fileManager.fileExists(atPath: mrpackIndexURL.path) {
            return try parseModrinthIndex(
                at: mrpackIndexURL,
                wrapperPrefix: wrapperPrefix,
                fallbackName: archiveNameBase(from: archiveURL)
            )
        }

        let curseForgeManifestURL = packageRoot.appendingPathComponent("manifest.json", isDirectory: false)
        if fileManager.fileExists(atPath: curseForgeManifestURL.path) {
            return try parseCurseForgeManifest(
                at: curseForgeManifestURL,
                wrapperPrefix: wrapperPrefix,
                fallbackName: archiveNameBase(from: archiveURL)
            )
        }

        let prismCfgURL = packageRoot.appendingPathComponent("instance.cfg", isDirectory: false)
        let mmcPackURL = packageRoot.appendingPathComponent("mmc-pack.json", isDirectory: false)
        if fileManager.fileExists(atPath: prismCfgURL.path) || fileManager.fileExists(atPath: mmcPackURL.path) {
            return try parsePrismOrMultiMC(
                packageRoot: packageRoot,
                wrapperPrefix: wrapperPrefix,
                fallbackName: archiveNameBase(from: archiveURL),
                fileManager: fileManager
            )
        }

        let blocksmithManifestURL = packageRoot.appendingPathComponent(BlocksmithArchiveManifest.manifestFileName, isDirectory: false)
        if fileManager.fileExists(atPath: blocksmithManifestURL.path) {
            return try parseBlocksmithArchive(
                at: blocksmithManifestURL,
                wrapperPrefix: wrapperPrefix
            )
        }

        throw ModpackError.unsupportedFormat(
            path: archiveURL.path,
            reason: "No supported manifest (modrinth.index.json, CurseForge manifest.json, Prism instance.cfg, or blocksmith-instance.json) was found."
        )
    }

    public func applyOverrides(
        from stagingDirectory: URL,
        overrideDirectories: [String],
        into gameDirectory: URL
    ) async throws -> [ModpackManagedFile] {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: gameDirectory, withIntermediateDirectories: true)

        var appliedByPath: [String: ModpackManagedFile] = [:]

        for overrideRelativeDir in overrideDirectories {
            let trimmedDir = overrideRelativeDir.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard !trimmedDir.isEmpty else { continue }
            try validateSafeRelativePath(trimmedDir)

            let sourceRoot = stagingDirectory.appendingPathComponent(trimmedDir, isDirectory: true)
            guard fileManager.fileExists(atPath: sourceRoot.path) else {
                continue
            }

            let enumerator = fileManager.enumerator(
                at: sourceRoot,
                includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey],
                options: []
            )
            let baseComponentsCount = sourceRoot.standardizedFileURL.pathComponents.count

            while let nextURL = enumerator?.nextObject() as? URL {
                let resourceValues = try nextURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                if resourceValues.isSymbolicLink == true {
                    throw ModpackError.unsafeArchiveEntry(path: nextURL.lastPathComponent)
                }
                guard resourceValues.isRegularFile == true else { continue }

                let filename = nextURL.lastPathComponent
                if filename == ".DS_Store" || filename == "session.lock" {
                    continue
                }

                let fullComponents = nextURL.standardizedFileURL.pathComponents
                let relComponents = Array(fullComponents.dropFirst(baseComponentsCount))
                let relativePath = relComponents.joined(separator: "/")
                try validateSafeRelativePath(relativePath)

                let destinationURL = gameDirectory.appendingPathComponent(relativePath, isDirectory: false)
                try fileManager.createDirectory(at: destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fileManager.fileExists(atPath: destinationURL.path) {
                    try fileManager.removeItem(at: destinationURL)
                }
                try fileManager.copyItem(at: nextURL, to: destinationURL)

                let data = try Data(contentsOf: destinationURL)
                appliedByPath[relativePath] = ModpackManagedFile(
                    relativePath: relativePath,
                    sha1: SHA1Digest.hex(of: data),
                    sha512: SHA512Digest.hex(of: data),
                    fileSize: data.count,
                    isOverride: true
                )
            }
        }

        return appliedByPath.values.sorted { $0.relativePath < $1.relativePath }
    }

    public func removeManagedFiles(
        _ relativePaths: [String],
        from gameDirectory: URL
    ) async throws {
        let fileManager = FileManager.default
        for rawPath in relativePaths {
            let normalized = rawPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            try validateSafeRelativePath(normalized)

            let lower = normalized.lowercased()
            if lower == "saves" || lower.hasPrefix("saves/") {
                continue
            }

            let targetURL = gameDirectory.appendingPathComponent(normalized, isDirectory: false)
            if fileManager.fileExists(atPath: targetURL.path) {
                try fileManager.removeItem(at: targetURL)
            }
        }
    }

    public func exportMrpack(
        instance: MinecraftInstance,
        gameDirectory: URL,
        installedManifest: InstalledContentManifest,
        to destinationURL: URL
    ) async throws -> URL {
        try instance.validate()
        let fileManager = FileManager.default
        let stagingDir = try await createStagingDirectory(prefix: "mrpack-export")
        defer {
            try? fileManager.removeItem(at: stagingDir)
        }

        do {
            var dependencies: [String: String] = [
                "minecraft": instance.gameVersion,
            ]
            if let loader = instance.loader, loader.isModded,
               let mrpackKey = Self.mrpackDependencyKey(for: loader.type) {
                dependencies[mrpackKey] = loader.version
            }

            let versionLabel = instance.modpack?.versionName ?? "1.0.0"
            let index = ModrinthIndexDTO(
                formatVersion: 1,
                game: "minecraft",
                versionId: versionLabel,
                name: instance.name,
                summary: "Exported from Blocksmith",
                files: [],
                dependencies: dependencies
            )
            let indexURL = stagingDir.appendingPathComponent("modrinth.index.json", isDirectory: false)
            try jsonStore.write(index, to: indexURL, fileManager: fileManager)

            let overridesDir = stagingDir.appendingPathComponent("overrides", isDirectory: true)
            try fileManager.createDirectory(at: overridesDir, withIntermediateDirectories: true)

            if fileManager.fileExists(atPath: gameDirectory.path) {
                for folder in Self.exportableSubdirectories {
                    let sourceFolder = gameDirectory.appendingPathComponent(folder, isDirectory: true)
                    guard fileManager.fileExists(atPath: sourceFolder.path) else { continue }
                    let targetFolder = overridesDir.appendingPathComponent(folder, isDirectory: true)
                    try copyDirectoryFilteringSystemFiles(from: sourceFolder, to: targetFolder, fileManager: fileManager)
                }
            }

            let tempArchiveURL = stagingDir.appendingPathComponent("export.mrpack", isDirectory: false)
            let zipResult = try await subprocessRunner.run(
                executableURL: zipExecutableURL,
                arguments: ["-r", "-q", tempArchiveURL.path, "modrinth.index.json", "overrides"],
                workingDirectoryURL: stagingDir
            )
            guard zipResult.exitCode == 0 else {
                let reason = [zipResult.stderr, zipResult.stdout]
                    .joined(separator: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                throw ModpackError.archiveOperationFailed(
                    path: destinationURL.path,
                    reason: reason.isEmpty ? "zip exited with status \(zipResult.exitCode)" : reason
                )
            }

            let parentDir = destinationURL.deletingLastPathComponent()
            try fileManager.createDirectory(at: parentDir, withIntermediateDirectories: true)
            if fileManager.fileExists(atPath: destinationURL.path) {
                _ = try fileManager.replaceItemAt(destinationURL, withItemAt: tempArchiveURL)
            } else {
                try fileManager.moveItem(at: tempArchiveURL, to: destinationURL)
            }

            logger.info("Exported instance \(instance.id.uuidString) as .mrpack to \(destinationURL.lastPathComponent)", category: .modpacks)
            return destinationURL
        } catch let error as ModpackError {
            throw error
        } catch {
            throw ModpackError.archiveOperationFailed(path: destinationURL.path, reason: error.localizedDescription)
        }
    }

    // MARK: - Validation & Parsing

    private func validateArchiveSafety(at archiveURL: URL) async throws {
        let namesResult = try await subprocessRunner.run(
            executableURL: unzipExecutableURL,
            arguments: ["-Z", "-1", archiveURL.path],
            workingDirectoryURL: nil
        )
        guard namesResult.exitCode == 0 else {
            let reason = [namesResult.stderr, namesResult.stdout]
                .joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw ModpackError.archiveOperationFailed(
                path: archiveURL.path,
                reason: reason.isEmpty ? "Unable to inspect archive entries." : reason
            )
        }

        let entryPaths = namesResult.stdout
            .split(whereSeparator: \.isNewline)
            .map(String.init)
        do {
            try ArchivePathValidator.validateEntryPaths(entryPaths)
        } catch let InstanceError.unsafeArchiveEntry(path) {
            throw ModpackError.unsafeArchiveEntry(path: path)
        }

        let infoResult = try await subprocessRunner.run(
            executableURL: unzipExecutableURL,
            arguments: ["-Z", archiveURL.path],
            workingDirectoryURL: nil
        )
        if infoResult.exitCode == 0 {
            do {
                try ArchivePathValidator.validateZipInfoListing(infoResult.stdout)
            } catch let InstanceError.unsafeArchiveEntry(path) {
                throw ModpackError.unsafeArchiveEntry(path: path)
            }
        }
    }

    /// Only plain HTTPS URLs on the allowlisted hosts may be used for `.mrpack` file downloads:
    /// no embedded credentials and no port other than the HTTPS default.
    private func isAllowedDownloadURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              url.user == nil,
              url.password == nil else {
            return false
        }
        if let port = url.port, port != 443 {
            return false
        }
        return allowedDownloadHosts.contains(host)
    }

    private func validateSafeRelativePath(_ path: String) throws {
        do {
            try ArchivePathValidator.validateEntryPaths([path])
        } catch let InstanceError.unsafeArchiveEntry(unsafe) {
            throw ModpackError.unsafeArchiveEntry(path: unsafe)
        }
    }

    private func resolvePackageRoot(in stagingDirectory: URL, fileManager: FileManager) -> (URL, String) {
        let knownManifests = [
            "modrinth.index.json",
            "manifest.json",
            "instance.cfg",
            "mmc-pack.json",
            BlocksmithArchiveManifest.manifestFileName,
        ]
        if knownManifests.contains(where: {
            fileManager.fileExists(atPath: stagingDirectory.appendingPathComponent($0).path)
        }) {
            return (stagingDirectory, "")
        }

        guard let topEntries = try? fileManager.contentsOfDirectory(
            at: stagingDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return (stagingDirectory, "")
        }

        let candidateDirs = topEntries.filter { entry in
            let name = entry.lastPathComponent
            guard name != "__MACOSX" else { return false }
            let isDir = (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            return isDir
        }

        if candidateDirs.count == 1, let singleDir = candidateDirs.first {
            return (singleDir, singleDir.lastPathComponent)
        }
        return (stagingDirectory, "")
    }

    private func parseModrinthIndex(
        at url: URL,
        wrapperPrefix: String,
        fallbackName: String
    ) throws -> ParsedModpackArchive {
        let data = try Data(contentsOf: url)
        let dto: ModrinthIndexDTO
        do {
            dto = try JSONDecoder().decode(ModrinthIndexDTO.self, from: data)
        } catch {
            throw ModpackError.invalidManifest(format: .modrinthMrpack, reason: error.localizedDescription)
        }

        guard dto.formatVersion == 1 else {
            throw ModpackError.invalidManifest(
                format: .modrinthMrpack,
                reason: "Unsupported formatVersion \(dto.formatVersion)."
            )
        }
        guard dto.game.lowercased() == "minecraft" else {
            throw ModpackError.invalidManifest(
                format: .modrinthMrpack,
                reason: "Unsupported game \"\(dto.game)\"."
            )
        }
        guard let gameVersion = dto.dependencies["minecraft"]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !gameVersion.isEmpty else {
            throw ModpackError.missingRequiredMetadata(field: "dependencies.minecraft")
        }

        let loader = parseModrinthLoader(from: dto.dependencies)
        var fileRefs: [ModpackFileReference] = []
        for file in dto.files {
            if file.env?.client?.lowercased() == "unsupported" {
                continue
            }
            try validateSafeRelativePath(file.path)

            let sha1 = file.hashes.sha1?.trimmingCharacters(in: .whitespacesAndNewlines)
            let sha512 = file.hashes.sha512?.trimmingCharacters(in: .whitespacesAndNewlines)
            guard sha1?.isEmpty == false || sha512?.isEmpty == false else {
                throw ModpackError.invalidManifest(
                    format: .modrinthMrpack,
                    reason: "File \(file.path) does not declare a sha1 or sha512 hash."
                )
            }

            let downloadURLs = file.downloads
                .compactMap(URL.init(string:))
                .filter(isAllowedDownloadURL)
            guard !downloadURLs.isEmpty else {
                throw ModpackError.invalidManifest(
                    format: .modrinthMrpack,
                    reason: "File \(file.path) has no HTTPS download from an allowed host (\(allowedDownloadHosts.sorted().joined(separator: ", ")))."
                )
            }
            fileRefs.append(
                ModpackFileReference(
                    relativePath: file.path,
                    downloads: downloadURLs,
                    sha1: sha1?.isEmpty == false ? sha1 : nil,
                    sha512: sha512?.isEmpty == false ? sha512 : nil,
                    fileSize: file.fileSize,
                    required: true
                )
            )
        }

        let name = dto.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? fallbackName : dto.name
        return ParsedModpackArchive(
            format: .modrinthMrpack,
            provider: .modrinth,
            name: name,
            versionName: dto.versionId,
            gameVersion: gameVersion,
            loader: loader,
            files: fileRefs,
            overrideRootDirectories: [
                prefixRelativePath(wrapperPrefix, "overrides"),
                prefixRelativePath(wrapperPrefix, "client-overrides"),
            ]
        )
    }

    private func parseCurseForgeManifest(
        at url: URL,
        wrapperPrefix: String,
        fallbackName: String
    ) throws -> ParsedModpackArchive {
        let data = try Data(contentsOf: url)
        let dto: CurseForgePackManifestDTO
        do {
            dto = try JSONDecoder().decode(CurseForgePackManifestDTO.self, from: data)
        } catch {
            throw ModpackError.invalidManifest(format: .curseForgeZip, reason: error.localizedDescription)
        }

        if let manifestType = dto.manifestType, manifestType != "minecraftModpack" {
            throw ModpackError.invalidManifest(
                format: .curseForgeZip,
                reason: "Unsupported manifestType \"\(manifestType)\"."
            )
        }
        let gameVersion = dto.minecraft.version.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !gameVersion.isEmpty else {
            throw ModpackError.missingRequiredMetadata(field: "minecraft.version")
        }

        let loader = parseCurseForgeLoader(from: dto.minecraft.modLoaders ?? [])
        let fileRefs = dto.files.map { file in
            ModpackFileReference(
                relativePath: "mods/cf-\(file.projectID)-\(file.fileID).jar",
                downloads: [],
                curseForgeProjectID: file.projectID,
                curseForgeFileID: file.fileID,
                required: file.required ?? true
            )
        }

        let overridesDir = (dto.overrides?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap {
            $0.isEmpty ? nil : $0
        } ?? "overrides"
        try validateSafeRelativePath(overridesDir)

        let packName = (dto.name?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap {
            $0.isEmpty ? nil : $0
        } ?? fallbackName

        return ParsedModpackArchive(
            format: .curseForgeZip,
            provider: .curseforge,
            name: packName,
            versionName: dto.version ?? "1.0.0",
            author: dto.author,
            gameVersion: gameVersion,
            loader: loader,
            recommendedMemoryMB: dto.minecraft.recommendedRam,
            files: fileRefs,
            overrideRootDirectories: [prefixRelativePath(wrapperPrefix, overridesDir)]
        )
    }

    private func parsePrismOrMultiMC(
        packageRoot: URL,
        wrapperPrefix: String,
        fallbackName: String,
        fileManager: FileManager
    ) throws -> ParsedModpackArchive {
        let cfgURL = packageRoot.appendingPathComponent("instance.cfg", isDirectory: false)
        var cfgValues: [String: String] = [:]
        if fileManager.fileExists(atPath: cfgURL.path),
           let cfgText = try? String(contentsOf: cfgURL, encoding: .utf8) {
            for rawLine in cfgText.split(whereSeparator: \.isNewline) {
                let line = rawLine.trimmingCharacters(in: .whitespaces)
                guard !line.isEmpty, !line.hasPrefix("#"), !line.hasPrefix("[") else { continue }
                if let equalsIdx = line.firstIndex(of: "=") {
                    let key = String(line[..<equalsIdx]).trimmingCharacters(in: .whitespaces)
                    let value = String(line[line.index(after: equalsIdx)...]).trimmingCharacters(in: .whitespaces)
                    cfgValues[key] = value
                }
            }
        }

        var gameVersion: String?
        var loader: LoaderConfiguration?
        let mmcURL = packageRoot.appendingPathComponent("mmc-pack.json", isDirectory: false)
        if fileManager.fileExists(atPath: mmcURL.path) {
            let mmcData = try Data(contentsOf: mmcURL)
            let mmc: PrismPackDTO
            do {
                mmc = try JSONDecoder().decode(PrismPackDTO.self, from: mmcData)
            } catch {
                throw ModpackError.invalidManifest(format: .prismMultiMC, reason: error.localizedDescription)
            }

            for component in mmc.components {
                switch component.uid {
                case "net.minecraft":
                    gameVersion = component.version
                case "net.fabricmc.fabric-loader":
                    loader = LoaderConfiguration(type: .fabric, version: component.version)
                case "org.quiltmc.quilt-loader":
                    loader = LoaderConfiguration(type: .quilt, version: component.version)
                case "net.minecraftforge":
                    loader = LoaderConfiguration(type: .forge, version: component.version)
                case "net.neoforged":
                    loader = LoaderConfiguration(type: .neoforge, version: component.version)
                default:
                    break
                }
            }
        }

        if gameVersion == nil, let cfgMcVersion = cfgValues["IntendedVersion"] ?? cfgValues["MinecraftVersion"] {
            gameVersion = cfgMcVersion
        }
        guard let resolvedGameVersion = gameVersion?.trimmingCharacters(in: .whitespacesAndNewlines),
              !resolvedGameVersion.isEmpty else {
            throw ModpackError.missingRequiredMetadata(field: "mmc-pack.json component net.minecraft")
        }

        let name = (cfgValues["name"]?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap {
            $0.isEmpty ? nil : $0
        } ?? fallbackName
        let recommendedMemory = cfgValues["MaxMemAlloc"].flatMap(Int.init)
        let jvmArguments = (cfgValues["JvmArgs"] ?? "")
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
            .filter { !$0.isEmpty }

        var overrideRoots: [String] = []
        if fileManager.fileExists(atPath: packageRoot.appendingPathComponent(".minecraft", isDirectory: true).path) {
            overrideRoots.append(prefixRelativePath(wrapperPrefix, ".minecraft"))
        } else if fileManager.fileExists(atPath: packageRoot.appendingPathComponent("minecraft", isDirectory: true).path) {
            overrideRoots.append(prefixRelativePath(wrapperPrefix, "minecraft"))
        }

        return ParsedModpackArchive(
            format: .prismMultiMC,
            provider: .prismMultiMC,
            name: name,
            versionName: "1.0.0",
            gameVersion: resolvedGameVersion,
            loader: loader,
            recommendedMemoryMB: recommendedMemory,
            jvmArguments: jvmArguments,
            files: [],
            overrideRootDirectories: overrideRoots
        )
    }

    private func parseBlocksmithArchive(
        at manifestURL: URL,
        wrapperPrefix: String
    ) throws -> ParsedModpackArchive {
        let manifest: BlocksmithArchiveManifest
        do {
            manifest = try jsonStore.read(
                BlocksmithArchiveManifest.self,
                from: manifestURL,
                maxSchemaVersion: BlocksmithArchiveManifest.currentSchemaVersion
            )
        } catch {
            throw ModpackError.invalidManifest(format: .blocksmithArchive, reason: error.localizedDescription)
        }

        guard manifest.format == BlocksmithArchiveManifest.formatIdentifier else {
            throw ModpackError.invalidManifest(
                format: .blocksmithArchive,
                reason: "Unsupported archive format \"\(manifest.format)\"."
            )
        }

        let instance = manifest.instance
        return ParsedModpackArchive(
            format: .blocksmithArchive,
            provider: instance.modpack?.provider ?? .localArchive,
            name: instance.name,
            versionName: instance.modpack?.versionName ?? "1.0.0",
            author: instance.modpack?.author,
            gameVersion: instance.gameVersion,
            loader: instance.loader,
            recommendedMemoryMB: instance.maximumMemoryMB,
            jvmArguments: instance.jvmArguments,
            files: [],
            overrideRootDirectories: [prefixRelativePath(wrapperPrefix, "minecraft")],
            projectID: instance.modpack?.projectID,
            versionID: instance.modpack?.versionID,
            sourceURL: instance.modpack?.sourceURL
        )
    }

    private func copyDirectoryFilteringSystemFiles(
        from sourceDir: URL,
        to targetDir: URL,
        fileManager: FileManager
    ) throws {
        try fileManager.createDirectory(at: targetDir, withIntermediateDirectories: true)
        let entries = try fileManager.contentsOfDirectory(
            at: sourceDir,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: []
        )

        for entry in entries {
            let name = entry.lastPathComponent
            if name == ".DS_Store" || name == "session.lock" {
                continue
            }
            let values = try entry.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if values.isSymbolicLink == true {
                continue
            }
            let dest = targetDir.appendingPathComponent(name)
            if values.isDirectory == true {
                try copyDirectoryFilteringSystemFiles(from: entry, to: dest, fileManager: fileManager)
            } else {
                if fileManager.fileExists(atPath: dest.path) {
                    try fileManager.removeItem(at: dest)
                }
                try fileManager.copyItem(at: entry, to: dest)
            }
        }
    }

    private func parseModrinthLoader(from dependencies: [String: String]) -> LoaderConfiguration? {
        if let fabric = dependencies["fabric-loader"] {
            return LoaderConfiguration(type: .fabric, version: fabric)
        }
        if let quilt = dependencies["quilt-loader"] {
            return LoaderConfiguration(type: .quilt, version: quilt)
        }
        if let neoforge = dependencies["neoforge"] {
            return LoaderConfiguration(type: .neoforge, version: neoforge)
        }
        if let forge = dependencies["forge"] {
            return LoaderConfiguration(type: .forge, version: forge)
        }
        return nil
    }

    private func parseCurseForgeLoader(from loaders: [CurseForgePackManifestDTO.ModLoaderDTO]) -> LoaderConfiguration? {
        guard let selected = loaders.first(where: { $0.primary == true }) ?? loaders.first else {
            return nil
        }
        let id = selected.id
        if id.hasPrefix("fabric-") {
            return LoaderConfiguration(type: .fabric, version: String(id.dropFirst("fabric-".count)))
        }
        if id.hasPrefix("quilt-") {
            return LoaderConfiguration(type: .quilt, version: String(id.dropFirst("quilt-".count)))
        }
        if id.hasPrefix("neoforge-") {
            return LoaderConfiguration(type: .neoforge, version: String(id.dropFirst("neoforge-".count)))
        }
        if id.hasPrefix("forge-") {
            return LoaderConfiguration(type: .forge, version: String(id.dropFirst("forge-".count)))
        }
        return nil
    }

    private func prefixRelativePath(_ wrapper: String, _ path: String) -> String {
        guard !wrapper.isEmpty else { return path }
        return "\(wrapper)/\(path)"
    }

    private func archiveNameBase(from url: URL) -> String {
        var name = url.lastPathComponent
        for suffix in [".blocksmith.zip", ".mrpack", ".zip"] {
            if name.lowercased().hasSuffix(suffix) {
                name = String(name.dropLast(suffix.count))
                break
            }
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Imported Modpack" : trimmed
    }

    private static func mrpackDependencyKey(for loader: LoaderConfiguration.LoaderType) -> String? {
        switch loader {
        case .fabric: "fabric-loader"
        case .quilt: "quilt-loader"
        case .forge: "forge"
        case .neoforge: "neoforge"
        case .vanilla: nil
        }
    }
}

private struct ModrinthIndexDTO: Codable {
    struct FileDTO: Codable {
        struct HashesDTO: Codable {
            let sha1: String?
            let sha512: String?
        }

        struct EnvDTO: Codable {
            let client: String?
            let server: String?
        }

        let path: String
        let hashes: HashesDTO
        let env: EnvDTO?
        let downloads: [String]
        let fileSize: Int?
    }

    let formatVersion: Int
    let game: String
    let versionId: String
    let name: String
    let summary: String?
    let files: [FileDTO]
    let dependencies: [String: String]
}

private struct CurseForgePackManifestDTO: Decodable {
    struct MinecraftDTO: Decodable {
        let version: String
        let modLoaders: [ModLoaderDTO]?
        let recommendedRam: Int?
    }

    struct ModLoaderDTO: Decodable {
        let id: String
        let primary: Bool?
    }

    struct FileEntryDTO: Decodable {
        let projectID: Int
        let fileID: Int
        let required: Bool?
    }

    let minecraft: MinecraftDTO
    let manifestType: String?
    let manifestVersion: Int?
    let name: String?
    let version: String?
    let author: String?
    let files: [FileEntryDTO]
    let overrides: String?
}

private struct PrismPackDTO: Decodable {
    struct ComponentDTO: Decodable {
        let uid: String
        let version: String
    }

    let formatVersion: Int?
    let components: [ComponentDTO]
}
