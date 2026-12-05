import Foundation

/// Logical logging categories mapped to `OSLog` categories in infrastructure.
public enum LogCategory: String, Sendable, CaseIterable {
    case app = "App"
    case instances = "Instances"
    case minecraft = "Minecraft"
    case downloads = "Downloads"
    case runtime = "Runtime"
    case launch = "Launch"
    case authentication = "Authentication"
    case loaders = "Loaders"
    case mods = "Mods"
    case modpacks = "Modpacks"
    case storage = "Storage"
}

/// Platform-agnostic structured logging interface for core layers.
///
/// Callers must never pass credentials, OAuth tokens, or authorization headers into log messages.
public protocol AppLogging: Sendable {
    func debug(_ message: String, category: LogCategory)
    func info(_ message: String, category: LogCategory)
    func warning(_ message: String, category: LogCategory)
    func error(_ message: String, category: LogCategory)
}
