import Foundation

/// Single downloadable file descriptor in Mojang version JSON.
public struct DownloadArtifact: Codable, Sendable, Equatable {
    public static let localArtifactPlaceholderURL = URL(string: "blocksmith://local-artifact")!

    public let path: String?
    public let sha1: String
    public let size: Int
    public let url: URL
    public let isLocallyGenerated: Bool

    enum CodingKeys: String, CodingKey {
        case path
        case sha1
        case size
        case url
        case isLocallyGenerated
    }

    public init(
        path: String? = nil,
        sha1: String,
        size: Int,
        url: URL,
        isLocallyGenerated: Bool = false
    ) {
        self.path = path
        self.sha1 = sha1
        self.size = size
        self.url = url
        self.isLocallyGenerated = isLocallyGenerated
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.path = try container.decodeIfPresent(String.self, forKey: .path)
        self.sha1 = try container.decodeIfPresent(String.self, forKey: .sha1) ?? ""
        self.size = try container.decodeIfPresent(Int.self, forKey: .size) ?? 0

        let rawURL = (try container.decodeIfPresent(String.self, forKey: .url) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if rawURL.isEmpty {
            self.url = Self.localArtifactPlaceholderURL
            self.isLocallyGenerated = true
        } else if let parsed = URL(string: rawURL) {
            self.url = parsed
            let explicitLocal = try container.decodeIfPresent(Bool.self, forKey: .isLocallyGenerated) ?? false
            self.isLocallyGenerated = explicitLocal || (parsed == Self.localArtifactPlaceholderURL)
        } else {
            throw DecodingError.dataCorruptedError(
                forKey: .url,
                in: container,
                debugDescription: "Invalid artifact URL: \(rawURL)"
            )
        }
    }
}

/// Top-level `downloads` section of a Mojang version JSON.
public struct VersionDownloads: Codable, Sendable, Equatable {
    public let client: DownloadArtifact?
    public let server: DownloadArtifact?
    public let clientMappings: DownloadArtifact?
    public let serverMappings: DownloadArtifact?

    enum CodingKeys: String, CodingKey {
        case client
        case server
        case clientMappings = "client_mappings"
        case serverMappings = "server_mappings"
    }

    public init(
        client: DownloadArtifact? = nil,
        server: DownloadArtifact? = nil,
        clientMappings: DownloadArtifact? = nil,
        serverMappings: DownloadArtifact? = nil
    ) {
        self.client = client
        self.server = server
        self.clientMappings = clientMappings
        self.serverMappings = serverMappings
    }
}

/// Reference to the Minecraft asset index JSON.
public struct AssetIndexReference: Codable, Sendable, Equatable {
    public let id: String
    public let sha1: String
    public let size: Int
    public let totalSize: Int?
    public let url: URL

    public init(id: String, sha1: String, size: Int, totalSize: Int? = nil, url: URL) {
        self.id = id
        self.sha1 = sha1
        self.size = size
        self.totalSize = totalSize
        self.url = url
    }
}

/// Declared Java runtime requirement inside Mojang version metadata.
public struct JavaVersionRequirement: Codable, Sendable, Equatable {
    public let component: String?
    public let majorVersion: Int

    public init(component: String? = nil, majorVersion: Int) {
        self.component = component
        self.majorVersion = majorVersion
    }
}

/// Artifact and legacy native classifier descriptors for a `MinecraftLibrary`.
public struct LibraryDownloads: Codable, Sendable, Equatable {
    public let artifact: DownloadArtifact?
    public let classifiers: [String: DownloadArtifact]?

    public init(artifact: DownloadArtifact? = nil, classifiers: [String: DownloadArtifact]? = nil) {
        self.artifact = artifact
        self.classifiers = classifiers
    }
}

/// Extraction exclusions for legacy native JARs.
public struct LibraryExtractRules: Codable, Sendable, Equatable {
    public let exclude: [String]

    public init(exclude: [String] = []) {
        self.exclude = exclude
    }
}

/// Library entry in Mojang or mod loader version metadata.
public struct MinecraftLibrary: Codable, Sendable, Equatable {
    public let name: String
    public let downloads: LibraryDownloads?
    public let url: URL?
    public let sha1: String?
    public let size: Int?
    public let rules: [MinecraftRule]?
    public let natives: [String: String]?
    public let extract: LibraryExtractRules?

    public init(
        name: String,
        downloads: LibraryDownloads? = nil,
        url: URL? = nil,
        sha1: String? = nil,
        size: Int? = nil,
        rules: [MinecraftRule]? = nil,
        natives: [String: String]? = nil,
        extract: LibraryExtractRules? = nil
    ) {
        self.name = name
        self.downloads = downloads
        self.url = url
        self.sha1 = sha1
        self.size = size
        self.rules = rules
        self.natives = natives
        self.extract = extract
    }
}

/// Polymorphic launch argument entry (either a literal string or a rule-guarded value/array).
public enum ArgumentValue: Codable, Sendable, Equatable {
    case literal(String)
    case conditional(rules: [MinecraftRule], values: [String])

    private enum CodingKeys: String, CodingKey {
        case rules
        case value
    }

    public init(from decoder: Decoder) throws {
        let singleContainer = try decoder.singleValueContainer()
        if let stringValue = try? singleContainer.decode(String.self) {
            self = .literal(stringValue)
            return
        }

        let keyed = try decoder.container(keyedBy: CodingKeys.self)
        let rules = try keyed.decodeIfPresent([MinecraftRule].self, forKey: .rules) ?? []
        if let single = try? keyed.decode(String.self, forKey: .value) {
            self = .conditional(rules: rules, values: [single])
        } else {
            let array = try keyed.decode([String].self, forKey: .value)
            self = .conditional(rules: rules, values: array)
        }
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .literal(let value):
            var container = encoder.singleValueContainer()
            try container.encode(value)
        case .conditional(let rules, let values):
            var keyed = encoder.container(keyedBy: CodingKeys.self)
            try keyed.encode(rules, forKey: .rules)
            if values.count == 1, let first = values.first {
                try keyed.encode(first, forKey: .value)
            } else {
                try keyed.encode(values, forKey: .value)
            }
        }
    }

    /// Evaluates this argument entry in `environment`, returning included flag strings.
    public func evaluate(in environment: EvaluationEnvironment) -> [String] {
        switch self {
        case .literal(let string):
            return [string]
        case .conditional(let rules, let values):
            return MinecraftRuleEvaluator.isAllowed(rules: rules, in: environment) ? values : []
        }
    }
}

/// Modern Mojang `arguments` container (`jvm` and `game`).
public struct VersionArguments: Codable, Sendable, Equatable {
    public let game: [ArgumentValue]?
    public let jvm: [ArgumentValue]?

    public init(game: [ArgumentValue]? = nil, jvm: [ArgumentValue]? = nil) {
        self.game = game
        self.jvm = jvm
    }
}

/// Complete Mojang or inherited mod-loader version metadata JSON (`<version>.json`).
public struct MinecraftVersionMetadata: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let inheritsFrom: String?
    public let type: VersionType?
    public let mainClass: String?
    public let arguments: VersionArguments?
    public let minecraftArguments: String?
    public let libraries: [MinecraftLibrary]
    public let downloads: VersionDownloads?
    public let assetIndex: AssetIndexReference?
    public let assets: String?
    public let javaVersion: JavaVersionRequirement?
    public let releaseTime: Date?
    public let time: Date?

    public init(
        id: String,
        inheritsFrom: String? = nil,
        type: VersionType? = nil,
        mainClass: String? = nil,
        arguments: VersionArguments? = nil,
        minecraftArguments: String? = nil,
        libraries: [MinecraftLibrary] = [],
        downloads: VersionDownloads? = nil,
        assetIndex: AssetIndexReference? = nil,
        assets: String? = nil,
        javaVersion: JavaVersionRequirement? = nil,
        releaseTime: Date? = nil,
        time: Date? = nil
    ) {
        self.id = id
        self.inheritsFrom = inheritsFrom
        self.type = type
        self.mainClass = mainClass
        self.arguments = arguments
        self.minecraftArguments = minecraftArguments
        self.libraries = libraries
        self.downloads = downloads
        self.assetIndex = assetIndex
        self.assets = assets
        self.javaVersion = javaVersion
        self.releaseTime = releaseTime
        self.time = time
    }
}
