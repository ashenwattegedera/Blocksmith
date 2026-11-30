import Foundation

/// Target execution environment against which Mojang OS, architecture, and feature rules are evaluated.
public struct EvaluationEnvironment: Sendable, Equatable {
    /// Mojang OS names.
    public enum OperatingSystem: String, Sendable, Equatable {
        case osx
        case linux
        case windows
    }

    /// Host/JVM CPU architectures.
    public enum Architecture: String, Sendable, Equatable {
        case arm64
        case x86_64
        case x86
    }

    public let os: OperatingSystem
    public let arch: Architecture
    public let osVersion: String
    public let features: [String: Bool]

    /// Standard Apple Silicon macOS environment.
    public static let macOSAppleSilicon = EvaluationEnvironment(
        os: .osx,
        arch: .arm64,
        osVersion: "14.0",
        features: [:]
    )

    /// Intel / Rosetta 2 macOS environment.
    public static let macOSIntel = EvaluationEnvironment(
        os: .osx,
        arch: .x86_64,
        osVersion: "14.0",
        features: [:]
    )

    public init(
        os: OperatingSystem,
        arch: Architecture,
        osVersion: String = "14.0",
        features: [String: Bool] = [:]
    ) {
        self.os = os
        self.arch = arch
        self.osVersion = osVersion
        self.features = features
    }
}

/// Conditional rule used by Mojang libraries and launch arguments.
public struct MinecraftRule: Codable, Sendable, Equatable {
    public enum Action: String, Codable, Sendable, Equatable {
        case allow
        case disallow
    }

    public struct OSRequirement: Codable, Sendable, Equatable {
        public let name: String?
        public let arch: String?
        public let version: String?

        public init(name: String? = nil, arch: String? = nil, version: String? = nil) {
            self.name = name
            self.arch = arch
            self.version = version
        }
    }

    public let action: Action
    public let os: OSRequirement?
    public let features: [String: Bool]?

    public init(
        action: Action,
        os: OSRequirement? = nil,
        features: [String: Bool]? = nil
    ) {
        self.action = action
        self.os = os
        self.features = features
    }
}

/// Evaluates Mojang `rules` arrays according to official launcher semantics.
public enum MinecraftRuleEvaluator: Sendable {
    /// Evaluates whether an entry guarded by `rules` applies in `environment`.
    ///
    /// When `rules` is `nil` or empty, the entry is unconditionally allowed.
    /// Otherwise, inclusion starts as `false` and the last matching rule sets the result.
    public static func isAllowed(
        rules: [MinecraftRule]?,
        in environment: EvaluationEnvironment
    ) -> Bool {
        guard let rules, !rules.isEmpty else {
            return true
        }

        var allowed = false
        for rule in rules where matches(rule, in: environment) {
            allowed = (rule.action == .allow)
        }
        return allowed
    }

    private static func matches(
        _ rule: MinecraftRule,
        in environment: EvaluationEnvironment
    ) -> Bool {
        if let osRequirement = rule.os {
            if let requiredName = osRequirement.name,
               requiredName.lowercased() != environment.os.rawValue {
                return false
            }

            if let requiredArch = osRequirement.arch,
               normalizeArch(requiredArch) != environment.arch.rawValue {
                return false
            }

            if let versionPattern = osRequirement.version,
               !matchesRegex(versionPattern, input: environment.osVersion) {
                return false
            }
        }

        if let requiredFeatures = rule.features {
            for (feature, expectedValue) in requiredFeatures {
                let actualValue = environment.features[feature] ?? false
                if actualValue != expectedValue {
                    return false
                }
            }
        }

        return true
    }

    private static func normalizeArch(_ raw: String) -> String {
        switch raw.lowercased() {
        case "aarch64", "arm64":
            "arm64"
        case "amd64", "x86_64", "x64":
            "x86_64"
        case "x86", "i386", "i686":
            "x86"
        default:
            raw.lowercased()
        }
    }

    private static func matchesRegex(_ pattern: String, input: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return false
        }
        let range = NSRange(input.startIndex..<input.endIndex, in: input)
        return regex.firstMatch(in: input, range: range) != nil
    }
}
