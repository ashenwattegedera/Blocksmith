import Foundation
import Observation

/// Presentation state and filtering for the live Console log viewer.
///
/// Bound to real `JavaProcessManager` output in Milestone 5.
@MainActor
@Observable
final class ConsoleViewModel {
    private(set) var entries: [ConsoleLogEntry]
    var searchText = ""
    var minimumLevel: ConsoleLogLevel = .debug
    var isAutoScrollEnabled = true

    init(entries: [ConsoleLogEntry] = []) {
        self.entries = entries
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
    }
}
