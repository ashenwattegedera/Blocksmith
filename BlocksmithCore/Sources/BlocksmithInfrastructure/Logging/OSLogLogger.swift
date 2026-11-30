import Foundation
import OSLog
import BlocksmithDomain

/// `OSLog`-backed `AppLogging` implementation under subsystem `"com.blocksmith.launcher"`.
public struct OSLogLogger: AppLogging, Sendable {
    public static let defaultSubsystem = "com.blocksmith.launcher"

    private let subsystem: String

    /// Creates an `OSLogLogger` using the given subsystem identifier.
    public init(subsystem: String = OSLogLogger.defaultSubsystem) {
        self.subsystem = subsystem
    }

    public func debug(_ message: String, category: LogCategory) {
        let logger = Logger(subsystem: subsystem, category: category.rawValue)
        logger.debug("\(message, privacy: .private)")
    }

    public func info(_ message: String, category: LogCategory) {
        let logger = Logger(subsystem: subsystem, category: category.rawValue)
        logger.info("\(message, privacy: .private)")
    }

    public func warning(_ message: String, category: LogCategory) {
        let logger = Logger(subsystem: subsystem, category: category.rawValue)
        logger.warning("\(message, privacy: .private)")
    }

    public func error(_ message: String, category: LogCategory) {
        let logger = Logger(subsystem: subsystem, category: category.rawValue)
        logger.error("\(message, privacy: .private)")
    }
}
