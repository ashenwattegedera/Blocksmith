import Foundation

/// Severity levels for live Console log entries.
enum ConsoleLogLevel: String, CaseIterable, Comparable, Sendable, Identifiable {
    case debug
    case info
    case warning
    case error

    var id: String { rawValue }

    var title: String {
        switch self {
        case .debug: "Debug"
        case .info: "Info"
        case .warning: "Warning"
        case .error: "Error"
        }
    }

    private var rank: Int {
        switch self {
        case .debug: 0
        case .info: 1
        case .warning: 2
        case .error: 3
        }
    }

    static func < (lhs: ConsoleLogLevel, rhs: ConsoleLogLevel) -> Bool {
        lhs.rank < rhs.rank
    }
}

/// Single timestamped log entry shown in `ConsoleView`.
struct ConsoleLogEntry: Identifiable, Sendable, Equatable {
    let id: UUID
    let timestamp: Date
    let level: ConsoleLogLevel
    let source: String
    let message: String

    init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        level: ConsoleLogLevel = .info,
        source: String,
        message: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.level = level
        self.source = source
        self.message = message
    }
}
