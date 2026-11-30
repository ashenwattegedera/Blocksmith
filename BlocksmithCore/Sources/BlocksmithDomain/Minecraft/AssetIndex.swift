import Foundation

/// Single content-addressed asset entry inside an asset index JSON.
public struct AssetObject: Codable, Sendable, Equatable {
    public let hash: String
    public let size: Int

    public init(hash: String, size: Int) {
        self.hash = hash
        self.size = size
    }

    /// Relative path under `assets/objects/` (`<first-2-hex>/<sha1>`).
    public var relativeObjectPath: String {
        "\(String(hash.prefix(2)))/\(hash)"
    }

    /// Official Mojang resource download URL for this object.
    public func downloadURL(
        baseURL: URL = URL(string: "https://resources.download.minecraft.net")!
    ) -> URL {
        baseURL
            .appendingPathComponent(String(hash.prefix(2)), isDirectory: true)
            .appendingPathComponent(hash, isDirectory: false)
    }
}

/// Parsed Minecraft asset index (`assets/indexes/<id>.json`).
public struct AssetIndex: Codable, Sendable, Equatable {
    public let objects: [String: AssetObject]
    public let mapToResources: Bool?
    public let isVirtual: Bool?

    enum CodingKeys: String, CodingKey {
        case objects
        case mapToResources = "map_to_resources"
        case isVirtual = "virtual"
    }

    public init(
        objects: [String: AssetObject],
        mapToResources: Bool? = nil,
        isVirtual: Bool? = nil
    ) {
        self.objects = objects
        self.mapToResources = mapToResources
        self.isVirtual = isVirtual
    }
}
