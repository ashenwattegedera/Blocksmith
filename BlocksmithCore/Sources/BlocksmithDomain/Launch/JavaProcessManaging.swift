import Foundation

/// Read-only running-process check used by instance lifecycle guards (such as delete protection).
public protocol RunningProcessChecking: Sendable {
    func isRunning(instanceID: UUID) async -> Bool
}

/// Manages active game subprocesses, streaming output events, rotating logs, and termination.
public protocol JavaProcessManaging: RunningProcessChecking, Sendable {
    /// Starts the game subprocess described by `command`, streaming lifecycle and log events.
    func start(
        command: LaunchCommand,
        logDirectoryURL: URL,
        retainedLogFiles: Int
    ) async throws -> AsyncStream<ProcessEvent>

    /// Requests graceful (`SIGTERM`) or forced (`SIGKILL`) termination for a running instance.
    func terminate(instanceID: UUID, force: Bool) async throws

    /// Returns metadata for all currently running instances.
    func runningInstances() async -> [RunningProcessInfo]
}
