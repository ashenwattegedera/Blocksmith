import Foundation

/// Supported mod and resource hosting platforms.
public enum ModProviderType: String, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case modrinth
    case curseforge

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .modrinth: "Modrinth"
        case .curseforge: "CurseForge"
        }
    }
}

/// Supported per-instance content categories.
public enum ContentKind: String, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case mod
    case resourcePack
    case shaderPack

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .mod: "Mods"
        case .resourcePack: "Resource Packs"
        case .shaderPack: "Shader Packs"
        }
    }

    public var singularName: String {
        switch self {
        case .mod: "Mod"
        case .resourcePack: "Resource Pack"
        case .shaderPack: "Shader Pack"
        }
    }

    public var folderName: String {
        switch self {
        case .mod: "mods"
        case .resourcePack: "resourcepacks"
        case .shaderPack: "shaderpacks"
        }
    }

    public var allowedExtensions: [String] {
        switch self {
        case .mod: ["jar"]
        case .resourcePack, .shaderPack: ["zip"]
        }
    }

    public var downloadCategory: DownloadArtifactCategory {
        switch self {
        case .mod: .mod
        case .resourcePack: .resourcePack
        case .shaderPack: .shaderPack
        }
    }
}

/// Query parameters for searching mods, resource packs, or shader packs.
public struct ModSearchQuery: Sendable, Equatable {
    public let query: String
    public let kind: ContentKind
    public let provider: ModProviderType
    public let gameVersion: String
    public let loader: LoaderConfiguration.LoaderType?
    public let limit: Int
    public let offset: Int

    public init(
        query: String,
        kind: ContentKind = .mod,
        provider: ModProviderType = .modrinth,
        gameVersion: String,
        loader: LoaderConfiguration.LoaderType? = nil,
        limit: Int = 20,
        offset: Int = 0
    ) {
        self.query = query
        self.kind = kind
        self.provider = provider
        self.gameVersion = gameVersion
        self.loader = loader
        self.limit = limit
        self.offset = offset
    }
}

/// Project summary returned by a `ModProviding` search query.
public struct ModSearchResult: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String { "\(provider.rawValue):\(projectID)" }
    public let provider: ModProviderType
    public let projectID: String
    public let slug: String
    public let title: String
    public let summary: String
    public let author: String
    public let kind: ContentKind
    public let downloadCount: Int
    public let iconURL: URL?
    public let webURL: URL?

    public init(
        provider: ModProviderType,
        projectID: String,
        slug: String,
        title: String,
        summary: String,
        author: String,
        kind: ContentKind,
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
        self.kind = kind
        self.downloadCount = downloadCount
        self.iconURL = iconURL
        self.webURL = webURL
    }
}

/// Relationship between a `ModProjectVersion` and another project/version.
public struct ModDependency: Codable, Sendable, Equatable, Hashable {
    public enum DependencyType: String, Codable, Sendable, Hashable {
        case required
        case optional
        case incompatible
        case embedded
    }

    public let projectID: String
    public let versionID: String?
    public let dependencyType: DependencyType

    public init(
        projectID: String,
        versionID: String? = nil,
        dependencyType: DependencyType
    ) {
        self.projectID = projectID
        self.versionID = versionID
        self.dependencyType = dependencyType
    }
}

/// Single downloadable file belonging to a `ModProjectVersion`.
public struct ModReleaseFile: Codable, Sendable, Equatable, Hashable {
    public let filename: String
    public let url: URL?
    public let size: Int?
    public let sha1: String?
    public let sha512: String?
    public let isPrimary: Bool

    public init(
        filename: String,
        url: URL?,
        size: Int? = nil,
        sha1: String? = nil,
        sha512: String? = nil,
        isPrimary: Bool = true
    ) {
        self.filename = filename
        self.url = url
        self.size = size
        self.sha1 = sha1?.lowercased()
        self.sha512 = sha512?.lowercased()
        self.isPrimary = isPrimary
    }
}

/// Concrete compatible release of a mod, resource pack, or shader pack.
public struct ModProjectVersion: Codable, Sendable, Equatable, Identifiable, Hashable {
    public let id: String
    public let provider: ModProviderType
    public let projectID: String
    public let name: String
    public let versionNumber: String
    public let gameVersions: [String]
    public let loaders: [LoaderConfiguration.LoaderType]
    public let files: [ModReleaseFile]
    public let dependencies: [ModDependency]
    public let publishedAt: Date?

    public init(
        id: String,
        provider: ModProviderType,
        projectID: String,
        name: String,
        versionNumber: String,
        gameVersions: [String] = [],
        loaders: [LoaderConfiguration.LoaderType] = [],
        files: [ModReleaseFile] = [],
        dependencies: [ModDependency] = [],
        publishedAt: Date? = nil
    ) {
        self.id = id
        self.provider = provider
        self.projectID = projectID
        self.name = name
        self.versionNumber = versionNumber
        self.gameVersions = gameVersions
        self.loaders = loaders
        self.files = files
        self.dependencies = dependencies
        self.publishedAt = publishedAt
    }

    public var primaryFile: ModReleaseFile? {
        files.first(where: \.isPrimary) ?? files.first
    }
}

/// Persistent tracking metadata for an installed mod, resource pack, or shader pack.
public struct InstalledContentRecord: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String { "\(kind.rawValue):\(baseFilename)" }
    public let kind: ContentKind
    public let baseFilename: String
    public let provider: ModProviderType
    public let projectID: String
    public let projectName: String
    public let versionID: String
    public let versionNumber: String
    public let sha1: String?
    public let sha512: String?
    public let installedAt: Date

    public init(
        kind: ContentKind,
        baseFilename: String,
        provider: ModProviderType,
        projectID: String,
        projectName: String,
        versionID: String,
        versionNumber: String,
        sha1: String? = nil,
        sha512: String? = nil,
        installedAt: Date = Date()
    ) {
        self.kind = kind
        self.baseFilename = ContentFilenameValidator.baseFilename(from: baseFilename)
        self.provider = provider
        self.projectID = projectID
        self.projectName = projectName
        self.versionID = versionID
        self.versionNumber = versionNumber
        self.sha1 = sha1?.lowercased()
        self.sha512 = sha512?.lowercased()
        self.installedAt = installedAt
    }
}

/// Schema-versioned per-instance manifest (`instances/<id>/metadata/installed_content.json`).
public struct InstalledContentManifest: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public var items: [InstalledContentRecord]

    public init(
        schemaVersion: Int = InstalledContentManifest.currentSchemaVersion,
        items: [InstalledContentRecord] = []
    ) {
        self.schemaVersion = schemaVersion
        self.items = items
    }

    public static var empty: InstalledContentManifest {
        InstalledContentManifest()
    }
}

/// Live UI/application view combining on-disk file state, optional tracked record, and available update.
public struct InstalledContentItem: Sendable, Equatable, Identifiable, Hashable {
    public var id: String { "\(kind.rawValue):\(baseFilename)" }
    public let kind: ContentKind
    public let filename: String
    public let baseFilename: String
    public let isEnabled: Bool
    public let fileSizeBytes: Int64
    public let record: InstalledContentRecord?
    public var availableUpdate: ModProjectVersion?

    public init(
        kind: ContentKind,
        filename: String,
        isEnabled: Bool,
        fileSizeBytes: Int64,
        record: InstalledContentRecord? = nil,
        availableUpdate: ModProjectVersion? = nil
    ) {
        self.kind = kind
        self.filename = filename
        self.baseFilename = ContentFilenameValidator.baseFilename(from: filename)
        self.isEnabled = isEnabled
        self.fileSizeBytes = fileSizeBytes
        self.record = record
        self.availableUpdate = availableUpdate
    }

    public var displayName: String {
        record?.projectName ?? baseFilename
    }
}

/// Validates and normalizes content filenames (`.jar`, `.zip`, `.disabled`) to prevent path traversal.
public enum ContentFilenameValidator: Sendable {
    public static let disabledSuffix = ".disabled"

    @discardableResult
    public static func validate(_ rawFilename: String) throws -> String {
        let trimmed = rawFilename.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed != ".",
              trimmed != "..",
              !trimmed.contains("/"),
              !trimmed.contains("\\"),
              !trimmed.contains("\0"),
              !trimmed.contains("..") else {
            throw ModError.invalidFilename(rawFilename)
        }
        return trimmed
    }

    public static func isDisabledFilename(_ filename: String) -> Bool {
        filename.lowercased().hasSuffix(disabledSuffix)
    }

    public static func baseFilename(from filename: String) -> String {
        if filename.lowercased().hasSuffix(disabledSuffix) {
            return String(filename.dropLast(disabledSuffix.count))
        }
        return filename
    }

    public static func toggledFilename(from filename: String, enabled: Bool) throws -> String {
        let valid = try validate(filename)
        let base = baseFilename(from: valid)
        return enabled ? base : "\(base)\(disabledSuffix)"
    }
}
