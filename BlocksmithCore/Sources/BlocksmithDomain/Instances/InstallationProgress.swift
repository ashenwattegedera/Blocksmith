import Foundation

/// Deterministic stages of the 7-stage Minecraft installation pipeline.
public enum InstallationStage: String, Sendable, Equatable, CaseIterable {
    case resolvingVersion
    case resolvingInheritance
    case resolvingDependencies
    case downloadingArtifacts
    case verifyingIntegrity
    case preparingInstance
    case committingInstallation
    case completed

    public var displayTitle: String {
        switch self {
        case .resolvingVersion: "Resolving Minecraft version"
        case .resolvingInheritance: "Resolving profile inheritance"
        case .resolvingDependencies: "Resolving libraries, natives, and assets"
        case .downloadingArtifacts: "Downloading artifacts"
        case .verifyingIntegrity: "Verifying SHA-1 integrity"
        case .preparingInstance: "Preparing instance directories"
        case .committingInstallation: "Committing staged installation"
        case .completed: "Installation ready"
        }
    }
}

/// Progress event emitted while installing or verifying a `MinecraftInstance`.
public struct InstallationProgressEvent: Sendable, Equatable {
    public let instanceID: UUID
    public let stage: InstallationStage
    public let completedFiles: Int
    public let totalFiles: Int
    public let currentFileEvent: DownloadBatchEvent?
    public let resolvedVersion: ResolvedMinecraftVersion?

    public init(
        instanceID: UUID,
        stage: InstallationStage,
        completedFiles: Int = 0,
        totalFiles: Int = 0,
        currentFileEvent: DownloadBatchEvent? = nil,
        resolvedVersion: ResolvedMinecraftVersion? = nil
    ) {
        self.instanceID = instanceID
        self.stage = stage
        self.completedFiles = completedFiles
        self.totalFiles = totalFiles
        self.currentFileEvent = currentFileEvent
        self.resolvedVersion = resolvedVersion
    }
}
