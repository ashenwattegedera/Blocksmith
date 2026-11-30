import Foundation

/// Parsed row from `/usr/libexec/java_home -V`.
public struct JavaHomeEntry: Sendable, Equatable {
    public let versionString: String
    public let architecture: JavaArchitecture
    public let vendor: String
    public let homeURL: URL

    public init(
        versionString: String,
        architecture: JavaArchitecture,
        vendor: String,
        homeURL: URL
    ) {
        self.versionString = versionString
        self.architecture = architecture
        self.vendor = vendor
        self.homeURL = homeURL.standardizedFileURL
    }
}

/// Parsed JVM metadata extracted from `java -version` output.
public struct ParsedJavaVersion: Sendable, Equatable {
    public let versionString: String
    public let majorVersion: Int
    public let vendor: String
    public let architectureHint: JavaArchitecture?

    public init(
        versionString: String,
        majorVersion: Int,
        vendor: String,
        architectureHint: JavaArchitecture? = nil
    ) {
        self.versionString = versionString
        self.majorVersion = majorVersion
        self.vendor = vendor
        self.architectureHint = architectureHint
    }
}

/// Pure Foundation parsers for `/usr/libexec/java_home -V`, `java -version`, and `lipo -archs` output.
public enum JavaVersionParser: Sendable {
    /// Parses macOS `/usr/libexec/java_home -V` output (`stderr`) into registered JDK home entries.
    public static func parseJavaHomeOutput(_ output: String) -> [JavaHomeEntry] {
        guard !output.localizedCaseInsensitiveContains("Unable to locate a Java Runtime") else {
            return []
        }

        var entries: [JavaHomeEntry] = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("Matching Java Virtual Machines") {
                continue
            }

            if let entry = parseModernJavaHomeLine(line) ?? parseLegacyJavaHomeLine(line) {
                entries.append(entry)
            }
        }
        return entries
    }

    /// Parses `java -version` output (typically printed to `stderr`) into structured metadata.
    public static func parseJavaVersionOutput(_ output: String) -> ParsedJavaVersion? {
        guard let versionRange = output.range(of: #"version\s+"([^"]+)""#, options: .regularExpression) else {
            return nil
        }

        let matchedSnippet = String(output[versionRange])
        guard let firstQuote = matchedSnippet.firstIndex(of: "\""),
              let lastQuote = matchedSnippet.lastIndex(of: "\""),
              firstQuote < lastQuote else {
            return nil
        }

        let versionString = String(matchedSnippet[matchedSnippet.index(after: firstQuote)..<lastQuote])
        guard let majorVersion = parseMajorVersion(from: versionString) else {
            return nil
        }

        let vendor = detectVendor(in: output)
        let archHint = detectArchitectureHint(in: output)
        return ParsedJavaVersion(
            versionString: versionString,
            majorVersion: majorVersion,
            vendor: vendor,
            architectureHint: archHint
        )
    }

    /// Extracts the Java feature/major version (`"1.8.0_432"` -> `8`, `"17.0.12"` -> `17`, `"21.0.5"` -> `21`).
    public static func parseMajorVersion(from versionString: String) -> Int? {
        let trimmed = versionString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let tokens = trimmed
            .split(whereSeparator: { !$0.isNumber })
            .compactMap { Int($0) }
        guard let first = tokens.first else { return nil }
        if first == 1, tokens.count > 1 {
            return tokens[1]
        }
        return first
    }

    /// Parses `lipo -archs <binary>` space-delimited architecture names.
    public static func parseLipoArchsOutput(_ output: String) -> JavaArchitecture {
        let tokens = Set(
            output
                .lowercased()
                .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
                .map(String.init)
        )
        let hasArm64 = tokens.contains("arm64") || tokens.contains("arm64e")
        let hasX86 = tokens.contains("x86_64") || tokens.contains("x86_64h")
        if hasArm64 && hasX86 {
            return .universal
        }
        if hasArm64 {
            return .arm64
        }
        if hasX86 {
            return .x86_64
        }
        return .unknown
    }

    private static func parseModernJavaHomeLine(_ line: String) -> JavaHomeEntry? {
        // Format: 21.0.5 (arm64) "Eclipse Adoptium" - "OpenJDK 21.0.5" /Library/Java/.../Contents/Home
        let pattern = #"^([^\s]+)\s+\(([^)]+)\)\s+"([^"]+)"\s+-\s+"[^"]*"\s+(/.*)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              match.numberOfRanges == 5,
              let versionRange = Range(match.range(at: 1), in: line),
              let archRange = Range(match.range(at: 2), in: line),
              let vendorRange = Range(match.range(at: 3), in: line),
              let pathRange = Range(match.range(at: 4), in: line) else {
            return nil
        }

        let version = String(line[versionRange])
        let arch = parseLipoArchsOutput(String(line[archRange]))
        let vendor = String(line[vendorRange])
        let path = String(line[pathRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        return JavaHomeEntry(
            versionString: version,
            architecture: arch,
            vendor: vendor,
            homeURL: URL(fileURLWithPath: path)
        )
    }

    private static func parseLegacyJavaHomeLine(_ line: String) -> JavaHomeEntry? {
        // Legacy format: 1.8.0_432, x86_64:	"Java SE 8"	/Library/Java/.../Contents/Home
        let pattern = #"^([^,\s]+),\s*([^:]+):\s+"([^"]+)"\s+(/.*)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              match.numberOfRanges == 5,
              let versionRange = Range(match.range(at: 1), in: line),
              let archRange = Range(match.range(at: 2), in: line),
              let vendorRange = Range(match.range(at: 3), in: line),
              let pathRange = Range(match.range(at: 4), in: line) else {
            return nil
        }

        let version = String(line[versionRange])
        let arch = parseLipoArchsOutput(String(line[archRange]))
        let vendor = String(line[vendorRange])
        let path = String(line[pathRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        return JavaHomeEntry(
            versionString: version,
            architecture: arch,
            vendor: vendor,
            homeURL: URL(fileURLWithPath: path)
        )
    }

    private static func detectVendor(in output: String) -> String {
        let lowercased = output.lowercased()
        if lowercased.contains("temurin") || lowercased.contains("adoptium") {
            return "Eclipse Adoptium"
        }
        if lowercased.contains("zulu") || lowercased.contains("azul") {
            return "Azul Zulu"
        }
        if lowercased.contains("graalvm") {
            return "GraalVM"
        }
        if lowercased.contains("corretto") {
            return "Amazon Corretto"
        }
        if lowercased.contains("microsoft") {
            return "Microsoft"
        }
        if lowercased.contains("homebrew") {
            return "Homebrew"
        }
        if lowercased.contains("java(tm)") || lowercased.contains("oracle") {
            return "Oracle"
        }
        return "OpenJDK"
    }

    private static func detectArchitectureHint(in output: String) -> JavaArchitecture? {
        let lowercased = output.lowercased()
        if lowercased.contains("aarch64") || lowercased.contains("arm64") {
            return .arm64
        }
        if lowercased.contains("x86_64") || lowercased.contains("amd64") {
            return .x86_64
        }
        return nil
    }
}
