import Foundation
import BlocksmithDomain

/// Application-layer boundary orchestrating the 7-stage Minecraft installation pipeline.
public protocol InstallationCoordinating: Sendable {
    /// Executes the 7-stage installation pipeline for `instance`, streaming live stage and download progress.
    func install(
        instance: MinecraftInstance,
        in environment: EvaluationEnvironment,
        forceRefreshMetadata: Bool
    ) -> AsyncThrowingStream<InstallationProgressEvent, Error>

    /// Convenience helper awaiting completion of `install(...)` and returning the resolved profile.
    func installAndWait(
        instance: MinecraftInstance,
        in environment: EvaluationEnvironment,
        forceRefreshMetadata: Bool
    ) async throws -> ResolvedMinecraftVersion

    /// Cleans up abandoned `staging/` directories from interrupted prior runs.
    @discardableResult
    func performStartupMaintenance() async -> Int
}

public extension InstallationCoordinating {
    func install(instance: MinecraftInstance) -> AsyncThrowingStream<InstallationProgressEvent, Error> {
        install(instance: instance, in: .macOSAppleSilicon, forceRefreshMetadata: false)
    }

    func installAndWait(instance: MinecraftInstance) async throws -> ResolvedMinecraftVersion {
        try await installAndWait(instance: instance, in: .macOSAppleSilicon, forceRefreshMetadata: false)
    }
}
