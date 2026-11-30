import Foundation

/// CPU architecture supported by a macOS Java runtime executable.
public enum JavaArchitecture: String, Codable, Sendable, Equatable, CaseIterable {
    case arm64
    case x86_64
    case universal
    case unknown

    /// Whether this runtime runs natively on Apple Silicon without Rosetta 2 translation.
    public var supportsAppleSiliconNative: Bool {
        self == .arm64 || self == .universal
    }

    /// Human-readable architecture label for UI badges and diagnostics.
    public var displayName: String {
        switch self {
        case .arm64: "Apple Silicon (arm64)"
        case .x86_64: "Intel (x86_64)"
        case .universal: "Universal"
        case .unknown: "Unknown"
        }
    }
}

/// Discovered or user-configured system Java runtime installation.
public struct JavaRuntime: Codable, Sendable, Equatable, Identifiable {
    /// Canonical filesystem path of the `java` binary.
    public let id: String

    /// Executable `java` binary URL (`<home>/bin/java` or explicit override).
    public let executableURL: URL

    /// Root JDK/JRE home directory (`Contents/Home` on standard macOS bundles).
    public let homeURL: URL

    /// Raw version string reported by the JVM (for example, `"21.0.5"` or `"1.8.0_432"`).
    public let versionString: String

    /// Parsed Java feature/major version (for example, `8`, `17`, `21`).
    public let majorVersion: Int

    /// Detected distribution vendor (for example, `"Eclipse Adoptium"` or `"Homebrew"`).
    public let vendor: String

    /// Detected Mach-O architecture of the `java` binary.
    public let architecture: JavaArchitecture

    /// Whether this runtime came from an explicit user override path rather than automatic discovery.
    public let isManualOverride: Bool

    public init(
        executableURL: URL,
        homeURL: URL,
        versionString: String,
        majorVersion: Int,
        vendor: String,
        architecture: JavaArchitecture,
        isManualOverride: Bool = false
    ) {
        let standardized = executableURL.standardizedFileURL
        self.id = standardized.path
        self.executableURL = standardized
        self.homeURL = homeURL.standardizedFileURL
        self.versionString = versionString
        self.majorVersion = majorVersion
        self.vendor = vendor
        self.architecture = architecture
        self.isManualOverride = isManualOverride
    }

    /// Enforces Mojang Java compatibility rules instead of blindly selecting the newest installed JDK.
    ///
    /// - Java 8 (`<= 8`): requires Java 8 (legacy Minecraft and Forge/LaunchWrapper break on Java 9+).
    /// - Java 9...20 (for example Java 16 / 17): requires exact major version match.
    /// - Java 21+: allows `majorVersion >= requiredMajorVersion`.
    public func isCompatible(withRequiredMajorVersion requiredMajor: Int) -> Bool {
        if requiredMajor <= 8 {
            return majorVersion == 8
        }
        if requiredMajor >= 21 {
            return majorVersion >= requiredMajor
        }
        return majorVersion == requiredMajor
    }
}
