import Foundation

/// Parsed Maven coordinate (`<group>:<artifact>:<version>[:<classifier>][@<packaging>]`).
public struct MavenCoordinate: Sendable, Equatable, Hashable {
    public let group: String
    public let artifact: String
    public let version: String
    public let classifier: String?
    public let packaging: String

    /// Parses and validates a Maven coordinate string.
    public init(rawValue: String) throws {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw MinecraftError.invalidMavenCoordinate(rawValue)
        }

        let baseCoordinate: String
        let packaging: String
        if let atIndex = trimmed.lastIndex(of: "@") {
            baseCoordinate = String(trimmed[..<atIndex])
            packaging = String(trimmed[trimmed.index(after: atIndex)...])
        } else {
            baseCoordinate = trimmed
            packaging = "jar"
        }

        let parts = baseCoordinate.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3 || parts.count == 4 else {
            throw MinecraftError.invalidMavenCoordinate(rawValue)
        }

        let group = parts[0]
        let artifact = parts[1]
        let version = parts[2]
        let classifier = parts.count == 4 ? parts[3] : nil

        let requiredComponents = [group, artifact, version, packaging] + (classifier.map { [$0] } ?? [])
        for component in requiredComponents {
            guard !component.isEmpty,
                  !component.contains(".."),
                  !component.contains("/"),
                  !component.contains("\\") else {
                throw MinecraftError.invalidMavenCoordinate(rawValue)
            }
        }

        self.group = group
        self.artifact = artifact
        self.version = version
        self.classifier = classifier
        self.packaging = packaging
    }

    /// Key used to deduplicate libraries during `inheritsFrom` merging (`group:artifact[:classifier]`).
    public var deduplicationKey: String {
        if let classifier {
            return "\(group):\(artifact):\(classifier)"
        }
        return "\(group):\(artifact)"
    }

    /// Relative Maven repository path (for example, `com/mojang/brigadier/1.3.10/brigadier-1.3.10.jar`).
    public var relativePath: String {
        let groupPath = group.replacingOccurrences(of: ".", with: "/")
        let classifierSuffix = classifier.map { "-\($0)" } ?? ""
        let filename = "\(artifact)-\(version)\(classifierSuffix).\(packaging)"
        return "\(groupPath)/\(artifact)/\(version)/\(filename)"
    }
}
