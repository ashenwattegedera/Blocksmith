import Foundation
import BlocksmithDomain

/// Input payload for creating a new `MinecraftInstance`.
public struct CreateInstanceRequest: Sendable, Equatable {
    /// Display name for the new instance.
    public var name: String

    /// Target Minecraft version identifier (for example, `"1.21.4"`).
    public var gameVersion: String

    /// Optional mod loader configuration.
    public var loader: LoaderConfiguration?

    /// Optional custom Java executable override.
    public var javaPath: URL?

    /// Optional `-Xms` override in megabytes; defaults to `LauncherSettings.defaultMinimumMemoryMB`.
    public var minimumMemoryMB: Int?

    /// Optional `-Xmx` override in megabytes; defaults to `LauncherSettings.defaultMaximumMemoryMB`.
    public var maximumMemoryMB: Int?

    /// Optional SF Symbol icon identifier.
    public var iconName: String?

    /// Creates an instance creation request.
    public init(
        name: String,
        gameVersion: String,
        loader: LoaderConfiguration? = nil,
        javaPath: URL? = nil,
        minimumMemoryMB: Int? = nil,
        maximumMemoryMB: Int? = nil,
        iconName: String? = nil
    ) {
        self.name = name
        self.gameVersion = gameVersion
        self.loader = loader
        self.javaPath = javaPath
        self.minimumMemoryMB = minimumMemoryMB
        self.maximumMemoryMB = maximumMemoryMB
        self.iconName = iconName
    }
}
