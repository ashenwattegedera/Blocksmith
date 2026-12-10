import Foundation

/// Single content-addressed asset entry inside an asset index JSON.
public struct AssetObject: Codable, Sendable, Equatable {
    public let hash: String
    public let size: Int

    public init(hash: String, size: Int) {
        self.hash = hash
        self.size = size
    }

    private enum CodingKeys: String, CodingKey {
        case hash
        case size
    }

    /// Decodes an asset entry, rejecting any `hash` that is not a 40-character hex SHA-1.
    ///
    /// The hash becomes a file path under `assets/objects/`, so it must never contain separators or `..`.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let hash = try container.decode(String.self, forKey: .hash)
        guard Self.isValidSHA1Hex(hash) else {
            throw DecodingError.dataCorruptedError(
                forKey: .hash,
                in: container,
                debugDescription: "Asset hash must be a 40-character hexadecimal SHA-1 digest."
            )
        }
        self.hash = hash
        self.size = try container.decode(Int.self, forKey: .size)
    }

    static func isValidSHA1Hex(_ value: String) -> Bool {
        value.count == 40 && value.allSatisfy(\.isHexDigit)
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
