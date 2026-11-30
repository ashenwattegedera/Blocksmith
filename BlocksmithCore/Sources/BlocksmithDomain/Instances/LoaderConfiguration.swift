import Foundation

/// Identifies the mod loader configured for a Minecraft instance.
public struct LoaderConfiguration: Codable, Sendable, Equatable, Hashable {
    /// Supported Minecraft mod loader families.
    public enum LoaderType: String, Codable, Sendable, CaseIterable, Hashable {
        case vanilla
        case fabric
        case forge
        case neoforge
        case quilt

        /// Human-readable loader name suitable for display.
        public var displayName: String {
            switch self {
            case .vanilla: "Vanilla"
            case .fabric: "Fabric"
            case .forge: "Forge"
            case .neoforge: "NeoForge"
            case .quilt: "Quilt"
            }
        }

        /// Whether this loader type supports installing mods.
        public var isModded: Bool {
            self != .vanilla
        }
    }

    /// The selected loader family.
    public var type: LoaderType

    /// The loader version string (for example, `"0.16.9"`).
    public var version: String

    /// Creates a mod loader configuration.
    /// - Parameters:
    ///   - type: The loader family.
    ///   - version: The loader version string.
    public init(type: LoaderType, version: String) {
        self.type = type
        self.version = version
    }

    /// Whether this configuration represents a modded environment.
    public var isModded: Bool {
        type.isModded
    }
}
