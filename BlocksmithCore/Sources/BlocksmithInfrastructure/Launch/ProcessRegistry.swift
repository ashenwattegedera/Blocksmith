import Foundation
import BlocksmithDomain

/// Actor tracking currently active game subprocesses by `UUID` for launch guards,
/// console termination, and instance deletion protection.
public actor ProcessRegistry: RunningProcessChecking {
    private struct Entry: Sendable {
        let info: RunningProcessInfo
        let terminateHandler: @Sendable (Bool) -> Void
    }

    private var entries: [UUID: Entry] = [:]

    public init() {}

    public func isRunning(instanceID: UUID) -> Bool {
        entries[instanceID] != nil
    }

    public func runningInstances() -> [RunningProcessInfo] {
        entries.values.map(\.info).sorted { $0.startedAt < $1.startedAt }
    }

    public func register(
        instanceID: UUID,
        info: RunningProcessInfo,
        terminateHandler: @escaping @Sendable (Bool) -> Void
    ) throws {
        guard entries[instanceID] == nil else {
            throw LaunchError.instanceAlreadyRunning(instanceID)
        }
        entries[instanceID] = Entry(info: info, terminateHandler: terminateHandler)
    }

    public func unregister(instanceID: UUID) {
        entries.removeValue(forKey: instanceID)
    }

    public func terminate(instanceID: UUID, force: Bool) throws {
        guard let entry = entries[instanceID] else {
            throw LaunchError.instanceNotRunning(instanceID)
        }
        entry.terminateHandler(force)
    }
}
