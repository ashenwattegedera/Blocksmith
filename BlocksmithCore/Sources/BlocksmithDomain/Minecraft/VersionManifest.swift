import Foundation

/// Mojang release classification in `version_manifest_v2.json`.
public enum VersionType: String, Codable, Sendable, Equatable, CaseIterable {
    case release
    case snapshot
    case oldBeta = "old_beta"
    case oldAlpha = "old_alpha"
}

/// Top-level Mojang `version_manifest_v2.json` index of all Minecraft releases.
public struct VersionManifest: Codable, Sendable, Equatable {
    /// Latest stable and snapshot version identifiers.
    public struct Latest: Codable, Sendable, Equatable {
        public let release: String
        public let snapshot: String

        public init(release: String, snapshot: String) {
            self.release = release
            self.snapshot = snapshot
        }
    }

    /// Summary entry for a single Minecraft release inside `version_manifest_v2.json`.
    public struct Summary: Codable, Sendable, Equatable, Identifiable {
        public let id: String
        public let type: VersionType
        public let url: URL
        public let time: Date
        public let releaseTime: Date
        public let sha1: String
        public let complianceLevel: Int?

        public init(
            id: String,
            type: VersionType,
            url: URL,
            time: Date,
            releaseTime: Date,
            sha1: String,
            complianceLevel: Int? = nil
        ) {
            self.id = id
            self.type = type
            self.url = url
            self.time = time
            self.releaseTime = releaseTime
            self.sha1 = sha1
            self.complianceLevel = complianceLevel
        }
    }

    public let latest: Latest
    public let versions: [Summary]

    public init(latest: Latest, versions: [Summary]) {
        self.latest = latest
        self.versions = versions
    }

    /// Looks up a version summary by exact `id`.
    public func version(id: String) -> Summary? {
        versions.first { $0.id == id }
    }
}
