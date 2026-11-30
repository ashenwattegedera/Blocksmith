import Foundation
import BlocksmithDomain

/// Application-layer boundary coordinating instance validation, runtime resolution,
/// argument building, and subprocess lifecycle tracking.
public protocol LaunchCoordinating: Sendable {
    func launch(instanceID: UUID, player: LaunchPlayerProfile) async throws -> AsyncStream<ProcessEvent>
    func stop(instanceID: UUID, force: Bool) async throws
    func isRunning(instanceID: UUID) async -> Bool
    func runningInstances() async -> [RunningProcessInfo]
    func discoverJavaRuntimes() async throws -> [JavaRuntime]
    func inspectJavaRuntime(at executableURL: URL) async throws -> JavaRuntime
}

public extension LaunchCoordinating {
    func launch(instanceID: UUID) async throws -> AsyncStream<ProcessEvent> {
        try await launch(instanceID: instanceID, player: .offlinePlaceholder())
    }
}
