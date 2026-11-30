import Foundation
import Observation
import BlocksmithDomain
import BlocksmithApplication

/// Presentation state and filtering for the live Console log viewer.
@MainActor
@Observable
final class ConsoleViewModel {
    private(set) var entries: [ConsoleLogEntry]
    private(set) var activeInstanceID: UUID?
    private(set) var activeInstanceName: String?
    private(set) var isProcessRunning = false
    private(set) var lastExitCode: Int32?
    private(set) var crashReportURL: URL?
    var searchText = ""
    var minimumLevel: ConsoleLogLevel = .debug
    var isAutoScrollEnabled = true

    private let launchCoordinator: LaunchCoordinating?
    private var streamTask: Task<Void, Never>?

    init(
        entries: [ConsoleLogEntry] = [],
        launchCoordinator: LaunchCoordinating? = nil
    ) {
        self.entries = entries
        self.launchCoordinator = launchCoordinator
    }

    var filteredEntries: [ConsoleLogEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter { entry in
            guard entry.level >= minimumLevel else { return false }
            guard !query.isEmpty else { return true }
            return entry.message.localizedCaseInsensitiveContains(query)
                || entry.source.localizedCaseInsensitiveContains(query)
        }
    }

    var formattedExportText: String {
        filteredEntries.map { entry in
            let timestamp = entry.timestamp.formatted(.iso8601)
            return "[\(timestamp)] [\(entry.level.title.uppercased())] [\(entry.source)] \(entry.message)"
        }
        .joined(separator: "\n")
    }

    func append(_ entry: ConsoleLogEntry) {
        entries.append(entry)
    }

    func clear() {
        entries.removeAll()
        if !isProcessRunning {
            lastExitCode = nil
            crashReportURL = nil
        }
    }

    /// Subscribes to live `ProcessEvent` output for a launched instance.
    func attach(
        to stream: AsyncStream<ProcessEvent>,
        instance: MinecraftInstance,
        onExit: (@MainActor () async -> Void)? = nil
    ) {
        streamTask?.cancel()
        activeInstanceID = instance.id
        activeInstanceName = instance.name
        isProcessRunning = true
        lastExitCode = nil
        crashReportURL = nil

        streamTask = Task { [weak self] in
            guard let self else { return }
            for await event in stream {
                if Task.isCancelled { break }
                switch event {
                case .started(_, let pid, let timestamp):
                    isProcessRunning = true
                    append(
                        ConsoleLogEntry(
                            timestamp: timestamp,
                            level: .info,
                            source: "Launcher",
                            message: "Started \"\(instance.name)\" (Minecraft \(instance.gameVersion), PID \(pid))"
                        )
                    )
                case .output(_, let outputStream, let line, let timestamp):
                    let source = switch outputStream {
                    case .stdout: instance.name
                    case .stderr: "\(instance.name) (stderr)"
                    case .system: "Launcher"
                    }
                    append(
                        ConsoleLogEntry(
                            timestamp: timestamp,
                            level: Self.inferLogLevel(stream: outputStream, line: line),
                            source: source,
                            message: line
                        )
                    )
                case .exited(_, let exitCode, let crashReportURL, let timestamp):
                    self.isProcessRunning = false
                    self.lastExitCode = exitCode
                    self.crashReportURL = crashReportURL
                    let suffix = crashReportURL.map { " · Crash report: \($0.lastPathComponent)" } ?? ""
                    append(
                        ConsoleLogEntry(
                            timestamp: timestamp,
                            level: exitCode == 0 ? .info : .error,
                            source: "Launcher",
                            message: "Process exited with code \(exitCode)\(suffix)"
                        )
                    )
                    await onExit?()
                }
            }
            self.isProcessRunning = false
            self.streamTask = nil
        }
    }

    /// Terminates the currently active Minecraft subprocess via `LaunchCoordinating`.
    func stopActiveProcess(force: Bool = false) async {
        guard let activeInstanceID, let launchCoordinator else { return }
        do {
            try await launchCoordinator.stop(instanceID: activeInstanceID, force: force)
        } catch {
            append(
                ConsoleLogEntry(
                    level: .error,
                    source: "Launcher",
                    message: "Failed to stop process: \(error.localizedDescription)"
                )
            )
        }
    }

    private static func inferLogLevel(stream: ProcessOutputStream, line: String) -> ConsoleLogLevel {
        if line.localizedCaseInsensitiveContains("/ERROR]")
            || line.localizedCaseInsensitiveContains("[ERROR]")
            || line.localizedCaseInsensitiveContains("/FATAL]")
            || line.localizedCaseInsensitiveContains("[FATAL]")
            || line.localizedCaseInsensitiveContains("Exception") {
            return .error
        }
        if line.localizedCaseInsensitiveContains("/WARN]")
            || line.localizedCaseInsensitiveContains("[WARN]") {
            return .warning
        }
        if line.localizedCaseInsensitiveContains("/DEBUG]")
            || line.localizedCaseInsensitiveContains("[DEBUG]") {
            return .debug
        }
        if line.localizedCaseInsensitiveContains("/INFO]")
            || line.localizedCaseInsensitiveContains("[INFO]") {
            return .info
        }
        return stream == .stderr ? .warning : .info
    }
}
