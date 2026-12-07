import Foundation

/// Supported modpack sources and formats.
public enum ModpackProviderType: String, Codable, Sendable, Equatable, CaseIterable, Identifiable, Hashable {
    case modrinth
    case curseforge
    case localArchive
    case prismMultiMC

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .modrinth: "Modrinth"
        case .curseforge: "CurseForge"
        case .localArchive: "Local Archive"
        case .prismMultiMC: "Prism / MultiMC"
        }
    }

    public var supportsRemoteCatalog: Bool {
        switch self {
        case .modrinth, .curseforge: true
        case .localArchive, .prismMultiMC: false
        }
    }
}

/// On-disk archive format identified when inspecting an imported modpack.
public enum ModpackFormat: String, Codable, Sendable, Equatable, CaseIterable, Hashable {
    case modrinthMrpack
    case curseForgeZip
    case prismMultiMC
    case blocksmithArchive

    public var displayName: String {
        switch self {
        case .modrinthMrpack: "Modrinth (.mrpack)"
        case .curseForgeZip: "CurseForge (.zip)"
        case .prismMultiMC: "Prism / MultiMC"
        case .blocksmithArchive: "Blocksmith Archive"
        }
    }
}

/// Tracks a single file installed or overwritten by a modpack so updates can compute exact diffs
/// without disturbing player saves or user-added files.
public struct ModpackManagedFile: Codable, Sendable, Equatable, Hashable {
    public let relativePath: String
    public let sha1: String?
    public let sha512: String?
    public let fileSize: Int?
    public let isOverride: Bool

    public init(
        relativePath: String,
        sha1: String? = nil,
        sha512: String? = nil,
        fileSize: Int? = nil,
        isOverride: Bool = false
    ) {
        self.relativePath = relativePath
        self.sha1 = sha1?.lowercased()
        self.sha512 = sha512?.lowercased()
        self.fileSize = fileSize
        self.isOverride = isOverride
    }
}

/// Modpack provenance and managed file tracking stored on `MinecraftInstance`.
public struct ModpackMetadata: Codable, Sendable, Equatable, Hashable {
    public let provider: ModpackProviderType
    public let format: ModpackFormat
    public var projectID: String?
    public var versionID: String?
    public var versionName: String
    public var packName: String
    public var author: String?
    public var sourceURL: URL?
    public var installedAt: Date
    public var managedFiles: [ModpackManagedFile]

    public init(
        provider: ModpackProviderType,
        format: ModpackFormat,
        projectID: String? = nil,
        versionID: String? = nil,
        versionName: String,
        packName: String,
        author: String? = nil,
        sourceURL: URL? = nil,
        installedAt: Date = Date(),
        managedFiles: [ModpackManagedFile] = []
    ) {
        self.provider = provider
        self.format = format
        self.projectID = projectID
        self.versionID = versionID
        self.versionName = versionName
        self.packName = packName
        self.author = author
        self.sourceURL = sourceURL
        self.installedAt = installedAt
        self.managedFiles = managedFiles
    }
}

/// Search hit for a remote modpack catalog entry.
public struct Modpack: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String { "\(provider.rawValue):\(projectID)" }
    public let provider: ModpackProviderType
    public let projectID: String
    public let slug: String
    public let title: String
    public let summary: String
    public let author: String
    public let downloadCount: Int
    public let iconURL: URL?
    public let webURL: URL?

    public init(
        provider: ModpackProviderType,
        projectID: String,
        slug: String,
        title: String,
        summary: String,
        author: String,
        downloadCount: Int = 0,
        iconURL: URL? = nil,
        webURL: URL? = nil
    ) {
        self.provider = provider
        self.projectID = projectID
        self.slug = slug
        self.title = title
        self.summary = summary
        self.author = author
        self.downloadCount = downloadCount
        self.iconURL = iconURL
        self.webURL = webURL
    }
}

/// Concrete downloadable version of a modpack.
public struct ModpackVersion: Codable, Sendable, Equatable, Identifiable, Hashable {
    public let id: String
    public let provider: ModpackProviderType
    public let projectID: String
    public let name: String
    public let versionNumber: String
    public let gameVersions: [String]
    public let loaders: [LoaderConfiguration.LoaderType]
    public let downloadURL: URL?
    public let filename: String
    public let fileSize: Int?
    public let sha1: String?
    public let sha512: String?
    public let publishedAt: Date?

    public init(
        id: String,
        provider: ModpackProviderType,
        projectID: String,
        name: String,
        versionNumber: String,
        gameVersions: [String] = [],
        loaders: [LoaderConfiguration.LoaderType] = [],
        downloadURL: URL? = nil,
        filename: String,
        fileSize: Int? = nil,
        sha1: String? = nil,
        sha512: String? = nil,
        publishedAt: Date? = nil
    ) {
        self.id = id
        self.provider = provider
        self.projectID = projectID
        self.name = name
        self.versionNumber = versionNumber
        self.gameVersions = gameVersions
        self.loaders = loaders
        self.downloadURL = downloadURL
        self.filename = filename
        self.fileSize = fileSize
        self.sha1 = sha1?.lowercased()
        self.sha512 = sha512?.lowercased()
        self.publishedAt = publishedAt
    }
}

/// Remote or CurseForge-indexed file referenced by a modpack manifest (`modrinth.index.json` or `manifest.json`).
public struct ModpackFileReference: Codable, Sendable, Equatable, Hashable {
    public let relativePath: String
    public let downloads: [URL]
    public let curseForgeProjectID: Int?
    public let curseForgeFileID: Int?
    public let sha1: String?
    public let sha512: String?
    public let fileSize: Int?
    public let required: Bool

    public init(
        relativePath: String,
        downloads: [URL] = [],
        curseForgeProjectID: Int? = nil,
        curseForgeFileID: Int? = nil,
        sha1: String? = nil,
        sha512: String? = nil,
        fileSize: Int? = nil,
        required: Bool = true
    ) {
        self.relativePath = relativePath
        self.downloads = downloads
        self.curseForgeProjectID = curseForgeProjectID
        self.curseForgeFileID = curseForgeFileID
        self.sha1 = sha1?.lowercased()
        self.sha512 = sha512?.lowercased()
        self.fileSize = fileSize
        self.required = required
    }
}

/// Parsed representation of an extracted modpack archive ready for installation or update diffing.
public struct ParsedModpackArchive: Sendable, Equatable {
    public let format: ModpackFormat
    public let provider: ModpackProviderType
    public let name: String
    public let versionName: String
    public let author: String?
    public let gameVersion: String
    public let loader: LoaderConfiguration?
    public let recommendedMemoryMB: Int?
    public let jvmArguments: [String]
    public let files: [ModpackFileReference]
    public let overrideRootDirectories: [String]
    public let projectID: String?
    public let versionID: String?
    public let sourceURL: URL?

    public init(
        format: ModpackFormat,
        provider: ModpackProviderType,
        name: String,
        versionName: String,
        author: String? = nil,
        gameVersion: String,
        loader: LoaderConfiguration? = nil,
        recommendedMemoryMB: Int? = nil,
        jvmArguments: [String] = [],
        files: [ModpackFileReference] = [],
        overrideRootDirectories: [String] = [],
        projectID: String? = nil,
        versionID: String? = nil,
        sourceURL: URL? = nil
    ) {
        self.format = format
        self.provider = provider
        self.name = name
        self.versionName = versionName
        self.author = author
        self.gameVersion = gameVersion
        self.loader = loader
        self.recommendedMemoryMB = recommendedMemoryMB
        self.jvmArguments = jvmArguments
        self.files = files
        self.overrideRootDirectories = overrideRootDirectories
        self.projectID = projectID
        self.versionID = versionID
        self.sourceURL = sourceURL
    }
}

/// Result of comparing a currently installed modpack state against a target update archive.
public struct ModpackUpdateDiff: Sendable, Equatable {
    public let currentVersion: String
    public let targetVersion: String
    public let targetGameVersion: String
    public let targetLoader: LoaderConfiguration?
    public let filesToAdd: [ModpackFileReference]
    public let filesToUpdate: [ModpackFileReference]
    public let filesToRemove: [String]
    public let unchangedCount: Int

    public init(
        currentVersion: String,
        targetVersion: String,
        targetGameVersion: String,
        targetLoader: LoaderConfiguration?,
        filesToAdd: [ModpackFileReference],
        filesToUpdate: [ModpackFileReference],
        filesToRemove: [String],
        unchangedCount: Int
    ) {
        self.currentVersion = currentVersion
        self.targetVersion = targetVersion
        self.targetGameVersion = targetGameVersion
        self.targetLoader = targetLoader
        self.filesToAdd = filesToAdd
        self.filesToUpdate = filesToUpdate
        self.filesToRemove = filesToRemove
        self.unchangedCount = unchangedCount
    }

    public var hasChanges: Bool {
        !filesToAdd.isEmpty || !filesToUpdate.isEmpty || !filesToRemove.isEmpty
    }
}

/// Supported export formats for instances and modpacks.
public enum ModpackExportFormat: String, CaseIterable, Sendable, Equatable, Identifiable {
    case blocksmithZip
    case modrinthMrpack

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .blocksmithZip: "Blocksmith Archive (.blocksmith.zip)"
        case .modrinthMrpack: "Modrinth Modpack (.mrpack)"
        }
    }
}

/// Real-time determinate progress snapshot emitted while installing or importing a modpack.
public struct ModpackInstallProgress: Sendable, Equatable {
    public enum Stage: String, Sendable, Equatable {
        case resolvingVersion
        case downloadingArchive
        case extractingArchive
        case downloadingFiles
        case applyingOverrides
        case finalizing

        public var displayTitle: String {
            switch self {
            case .resolvingVersion: "Resolving version"
            case .downloadingArchive: "Downloading pack"
            case .extractingArchive: "Extracting archive"
            case .downloadingFiles: "Downloading files"
            case .applyingOverrides: "Applying overrides"
            case .finalizing: "Finalizing instance"
            }
        }
    }

    public let stage: Stage
    public let fractionCompleted: Double
    public let completedFiles: Int
    public let totalFiles: Int
    public let currentFileName: String?

    public init(
        stage: Stage,
        fractionCompleted: Double,
        completedFiles: Int = 0,
        totalFiles: Int = 0,
        currentFileName: String? = nil
    ) {
        self.stage = stage
        self.fractionCompleted = min(max(fractionCompleted, 0), 1)
        self.completedFiles = max(0, completedFiles)
        self.totalFiles = max(0, totalFiles)
        self.currentFileName = currentFileName
    }
}
