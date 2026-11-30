import Foundation

/// Errors raised while discovering, probing, or validating system Java runtimes.
public enum JavaRuntimeError: Error, LocalizedError, Sendable, Equatable {
    case executableNotFound(path: String)
    case notExecutable(path: String)
    case probeFailed(path: String, reason: String)
    case incompatibleVersion(path: String, foundMajor: Int, requiredMajor: Int)
    case noCompatibleRuntimeFound(requiredMajor: Int, discoveredVersions: [Int])
    case unsupportedArchitecture(path: String, architecture: JavaArchitecture)

    public var errorDescription: String? {
        switch self {
        case .executableNotFound(let path):
            return "Java executable not found at \"\(path)\"."
        case .notExecutable(let path):
            return "Java binary at \"\(path)\" is not executable."
        case .probeFailed(let path, let reason):
            return "Failed to probe Java runtime at \"\(path)\": \(reason)."
        case .incompatibleVersion(let path, let foundMajor, let requiredMajor):
            return "Java runtime at \"\(path)\" is Java \(foundMajor), which is incompatible with required Java \(requiredMajor)."
        case .noCompatibleRuntimeFound(let requiredMajor, let discoveredVersions):
            if discoveredVersions.isEmpty {
                return "No compatible Java \(requiredMajor) runtime was found on this Mac."
            }
            let foundList = discoveredVersions.map { "Java \($0)" }.joined(separator: ", ")
            return "No compatible Java \(requiredMajor) runtime found (installed: \(foundList))."
        case .unsupportedArchitecture(let path, let architecture):
            return "Java runtime at \"\(path)\" has unsupported architecture (\(architecture.displayName))."
        }
    }
}
