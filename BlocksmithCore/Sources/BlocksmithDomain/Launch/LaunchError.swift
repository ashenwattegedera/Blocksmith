import Foundation

/// Domain errors raised while assembling launch commands or managing game processes.
public enum LaunchError: Error, LocalizedError, Sendable, Equatable {
    case instanceAlreadyRunning(UUID)
    case instanceNotRunning(UUID)
    case authenticationRequired
    case missingClientJAR(path: String)
    case missingLibrary(path: String)
    case missingMainClass(versionID: String)
    case missingLoaderProfile(loader: LoaderConfiguration.LoaderType, version: String)
    case processLaunchFailed(reason: String)
    case unexpectedTermination(exitCode: Int32, crashReportURL: URL?)

    public var errorDescription: String? {
        switch self {
        case .instanceAlreadyRunning(let id):
            return "Instance \(id.uuidString) is already running."
        case .instanceNotRunning(let id):
            return "Instance \(id.uuidString) is not currently running."
        case .authenticationRequired:
            return "Sign in with a Microsoft account that owns Minecraft: Java Edition before launching."
        case .missingClientJAR(let path):
            return "Minecraft client JAR is missing at \"\(path)\". Run Install / Verify Files first."
        case .missingLibrary(let path):
            return "Required library is missing at \"\(path)\". Run Install / Verify Files first."
        case .missingMainClass(let versionID):
            return "Resolved profile \(versionID) does not declare a mainClass."
        case let .missingLoaderProfile(loader, version):
            return "\(loader.displayName) \(version) metadata profile is missing. Run Install / Verify Files before launching."
        case .processLaunchFailed(let reason):
            return "Failed to launch Java process: \(reason)."
        case .unexpectedTermination(let exitCode, let crashReportURL):
            if let crashReportURL {
                return "Minecraft exited with code \(exitCode). Crash report saved at \"\(crashReportURL.lastPathComponent)\"."
            }
            return "Minecraft exited unexpectedly with status code \(exitCode)."
        }
    }
}
