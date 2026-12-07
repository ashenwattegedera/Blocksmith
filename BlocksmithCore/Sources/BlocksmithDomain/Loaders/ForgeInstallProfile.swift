import Foundation

/// Client/server value entry inside Forge or NeoForge `install_profile.json` `data`.
public struct SidedDataEntry: Codable, Sendable, Equatable {
    public let client: String
    public let server: String?

    public init(client: String, server: String? = nil) {
        self.client = client
        self.server = server
    }
}

/// Single Java processor step declared in Forge or NeoForge `install_profile.json`.
public struct LoaderProcessor: Codable, Sendable, Equatable {
    public let sides: [String]?
    public let jar: String
    public let classpath: [String]
    public let args: [String]
    public let outputs: [String: String]?

    public init(
        sides: [String]? = nil,
        jar: String,
        classpath: [String] = [],
        args: [String] = [],
        outputs: [String: String]? = nil
    ) {
        self.sides = sides
        self.jar = jar
        self.classpath = classpath
        self.args = args
        self.outputs = outputs
    }

    /// Returns `true` when this processor executes for client installations.
    public var appliesToClient: Bool {
        guard let sides, !sides.isEmpty else {
            return true
        }
        return sides.contains { $0.caseInsensitiveCompare("client") == .orderedSame }
    }
}

/// Decoded Forge / NeoForge `install_profile.json` document.
public struct ForgeInstallProfile: Codable, Sendable, Equatable {
    public let spec: Int?
    public let profile: String?
    public let version: String
    public let minecraft: String
    public let json: String?
    public let libraries: [MinecraftLibrary]
    public let data: [String: SidedDataEntry]
    public let processors: [LoaderProcessor]

    public init(
        spec: Int? = nil,
        profile: String? = nil,
        version: String,
        minecraft: String,
        json: String? = nil,
        libraries: [MinecraftLibrary] = [],
        data: [String: SidedDataEntry] = [:],
        processors: [LoaderProcessor] = []
    ) {
        self.spec = spec
        self.profile = profile
        self.version = version
        self.minecraft = minecraft
        self.json = json
        self.libraries = libraries
        self.data = data
        self.processors = processors
    }
}

/// Concrete processor execution specification after resolving Maven coordinates and data placeholders.
public struct ResolvedProcessorInvocation: Sendable, Equatable {
    public let jarCoordinate: MavenCoordinate
    public let classpathCoordinates: [MavenCoordinate]
    public let arguments: [String]
    /// Expected outputs keyed by absolute file path, mapped to their lowercase SHA-1 hex digest.
    public let outputs: [String: String]

    public init(
        jarCoordinate: MavenCoordinate,
        classpathCoordinates: [MavenCoordinate],
        arguments: [String],
        outputs: [String: String] = [:]
    ) {
        self.jarCoordinate = jarCoordinate
        self.classpathCoordinates = classpathCoordinates
        self.arguments = arguments
        self.outputs = outputs
    }
}

/// Pure domain resolver translating Forge / NeoForge `install_profile.json` processors into client invocations.
public enum ForgeProcessorResolver: Sendable {
    public static func resolveClientProcessors(
        from profile: ForgeInstallProfile,
        clientJARURL: URL,
        librariesRootURL: URL,
        extractedInstallerDirectoryURL: URL
    ) throws -> [ResolvedProcessorInvocation] {
        var resolvedData: [String: String] = [
            "SIDE": "client",
            "MINECRAFT_JAR": clientJARURL.standardizedFileURL.path,
            "ROOT": librariesRootURL.standardizedFileURL.path,
            "INSTALLER": extractedInstallerDirectoryURL.standardizedFileURL.path,
        ]

        for (key, entry) in profile.data {
            resolvedData[key] = try resolveToken(
                entry.client,
                dataValues: [:],
                librariesRootURL: librariesRootURL,
                extractedInstallerDirectoryURL: extractedInstallerDirectoryURL
            )
        }

        var invocations: [ResolvedProcessorInvocation] = []
        for processor in profile.processors where processor.appliesToClient {
            let jarCoord = try MavenCoordinate(rawValue: processor.jar)
            let classpathCoords = try processor.classpath.map { try MavenCoordinate(rawValue: $0) }
            let resolvedArgs = try processor.args.map { arg in
                try resolveToken(
                    arg,
                    dataValues: resolvedData,
                    librariesRootURL: librariesRootURL,
                    extractedInstallerDirectoryURL: extractedInstallerDirectoryURL
                )
            }

            var resolvedOutputs: [String: String] = [:]
            for (rawPath, rawHash) in processor.outputs ?? [:] {
                let outputPath = try resolveToken(
                    rawPath,
                    dataValues: resolvedData,
                    librariesRootURL: librariesRootURL,
                    extractedInstallerDirectoryURL: extractedInstallerDirectoryURL
                )
                let expectedHash = try resolveToken(
                    rawHash,
                    dataValues: resolvedData,
                    librariesRootURL: librariesRootURL,
                    extractedInstallerDirectoryURL: extractedInstallerDirectoryURL
                )
                // Outputs are read back for verification, so they must stay inside the directories
                // the installer writes to, and must declare a real SHA-1 digest.
                guard isPath(outputPath, inside: librariesRootURL)
                    || isPath(outputPath, inside: extractedInstallerDirectoryURL) else {
                    throw MinecraftError.unsafeArtifactPath(outputPath)
                }
                let normalizedHash = expectedHash.lowercased()
                guard normalizedHash.count == 40, normalizedHash.allSatisfy(\.isHexDigit) else {
                    throw MinecraftError.invalidMetadata(
                        versionID: profile.version,
                        reason: "Processor output \(rawPath) declares an invalid SHA-1 \"\(expectedHash)\"."
                    )
                }
                resolvedOutputs[outputPath] = normalizedHash
            }

            invocations.append(
                ResolvedProcessorInvocation(
                    jarCoordinate: jarCoord,
                    classpathCoordinates: classpathCoords,
                    arguments: resolvedArgs,
                    outputs: resolvedOutputs
                )
            )
        }

        return invocations
    }

    private static func resolveToken(
        _ rawToken: String,
        dataValues: [String: String],
        librariesRootURL: URL,
        extractedInstallerDirectoryURL: URL
    ) throws -> String {
        if rawToken.count >= 2, rawToken.hasPrefix("'"), rawToken.hasSuffix("'") {
            return String(rawToken.dropFirst().dropLast())
        }

        if rawToken.count >= 2, rawToken.hasPrefix("["), rawToken.hasSuffix("]") {
            let coordString = String(rawToken.dropFirst().dropLast())
            let coordinate = try MavenCoordinate(rawValue: coordString)
            return appendRelativePath(coordinate.relativePath, to: librariesRootURL).standardizedFileURL.path
        }

        if rawToken.hasPrefix("/") {
            let trimmed = String(rawToken.dropFirst())
            guard ArchivePathValidator.isSafeRelativePath(trimmed) else {
                throw MinecraftError.unsafeArtifactPath(rawToken)
            }
            return appendRelativePath(trimmed, to: extractedInstallerDirectoryURL).standardizedFileURL.path
        }

        var output = rawToken
        for (key, replacement) in dataValues where output.contains("{\(key)}") {
            output = output.replacingOccurrences(of: "{\(key)}", with: replacement)
        }
        return output
    }

    /// Returns `true` when the absolute `path` lies strictly inside `directory` after normalization.
    private static func isPath(_ path: String, inside directory: URL) -> Bool {
        guard path.hasPrefix("/") else { return false }
        let standardizedPath = URL(fileURLWithPath: path).standardizedFileURL.path
        let directoryPath = directory.standardizedFileURL.path
        let directoryPrefix = directoryPath.hasSuffix("/") ? directoryPath : directoryPath + "/"
        return standardizedPath.hasPrefix(directoryPrefix)
    }

    private static func appendRelativePath(_ relativePath: String, to baseURL: URL) -> URL {
        let segments = relativePath.split(separator: "/").map(String.init)
        return segments.reduce(baseURL) { partial, segment in
            partial.appendingPathComponent(segment)
        }
    }
}
