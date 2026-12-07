import Foundation

/// Merges a child-to-root `inheritsFrom` chain of `MinecraftVersionMetadata` into a `ResolvedMinecraftVersion`.
public enum MinecraftVersionMerger: Sendable {
    private static let defaultLibrariesBaseURL = URL(string: "https://libraries.minecraft.net")!

    /// Merges `chain` (ordered `[child, ..., rootParent]`) evaluated for `environment`.
    public static func merge(
        chain: [MinecraftVersionMetadata],
        in environment: EvaluationEnvironment = .macOSAppleSilicon
    ) throws -> ResolvedMinecraftVersion {
        guard let child = chain.first else {
            throw MinecraftError.invalidMetadata(
                versionID: "<empty>",
                reason: "Version inheritance chain cannot be empty."
            )
        }

        var seenVersionIDs = Set<String>()
        for entry in chain {
            // Version IDs become directory and file names (`versions/<id>/<id>.jar`, natives folders).
            try validatePathComponent(entry.id)
            if !seenVersionIDs.insert(entry.id).inserted {
                throw MinecraftError.cyclicInheritance(chain.map(\.id))
            }
        }

        guard let mainClass = chain.compactMap(\.mainClass).first, !mainClass.isEmpty else {
            throw MinecraftError.missingMainClass(versionID: child.id)
        }

        let clientDownload = chain.compactMap { $0.downloads?.client }.first
        let assetIndex = chain.compactMap(\.assetIndex).first
        let assetsID = chain.compactMap(\.assets).first ?? assetIndex?.id
        if let assetIndexID = assetIndex?.id {
            try validatePathComponent(assetIndexID)
        }
        if let assetsID {
            try validatePathComponent(assetsID)
        }
        let requiredJava = resolveRequiredJavaMajorVersion(chain: chain)

        let libraries = try mergeLibraries(chain: chain, in: environment)

        var jvmArguments: [ArgumentValue] = []
        var gameArguments: [ArgumentValue] = []
        for metadata in chain.reversed() {
            if let jvm = metadata.arguments?.jvm {
                jvmArguments.append(contentsOf: jvm)
            }
            if let game = metadata.arguments?.game {
                gameArguments.append(contentsOf: game)
            }
        }

        let legacyArguments = chain.compactMap(\.minecraftArguments).first

        return ResolvedMinecraftVersion(
            id: child.id,
            inheritanceChain: chain.map(\.id),
            mainClass: mainClass,
            clientDownload: clientDownload,
            assetIndex: assetIndex,
            assetsID: assetsID,
            requiredJavaMajorVersion: requiredJava,
            libraries: libraries,
            jvmArguments: jvmArguments,
            gameArguments: gameArguments,
            legacyMinecraftArguments: legacyArguments,
            environment: environment
        )
    }

    private static func mergeLibraries(
        chain: [MinecraftVersionMetadata],
        in environment: EvaluationEnvironment
    ) throws -> [ResolvedLibrary] {
        var resolved: [ResolvedLibrary] = []
        var seenKeys = Set<String>()

        // Child libraries are evaluated first so child versions override parent versions.
        for metadata in chain {
            for library in metadata.libraries {
                guard MinecraftRuleEvaluator.isAllowed(rules: library.rules, in: environment) else {
                    continue
                }

                let coordinate = try MavenCoordinate(rawValue: library.name)
                let baseURL = library.url ?? defaultLibrariesBaseURL

                if let artifact = library.downloads?.artifact {
                    let key = coordinate.deduplicationKey
                    if seenKeys.insert(key).inserted {
                        let relativePath = try validatedRelativePath(artifact.path ?? coordinate.relativePath)
                        let isNative = coordinate.classifier?.hasPrefix("natives-") == true
                        resolved.append(
                            ResolvedLibrary(
                                coordinate: coordinate,
                                relativePath: relativePath,
                                downloadURL: artifact.url,
                                sha1: artifact.sha1.isEmpty ? nil : artifact.sha1,
                                size: artifact.size > 0 ? artifact.size : nil,
                                isNative: isNative,
                                extractExcludes: library.extract?.exclude ?? [],
                                isLocallyGenerated: artifact.isLocallyGenerated
                            )
                        )
                    }
                } else if library.natives == nil, library.downloads?.classifiers == nil {
                    let key = coordinate.deduplicationKey
                    if seenKeys.insert(key).inserted {
                        let relativePath = coordinate.relativePath
                        let downloadURL = baseURL.appendingPathComponent(relativePath, isDirectory: false)
                        resolved.append(
                            ResolvedLibrary(
                                coordinate: coordinate,
                                relativePath: relativePath,
                                downloadURL: downloadURL,
                                sha1: library.sha1,
                                size: library.size,
                                isNative: coordinate.classifier?.hasPrefix("natives-") == true,
                                extractExcludes: library.extract?.exclude ?? []
                            )
                        )
                    }
                }

                if let nativeTemplate = library.natives?[environment.os.rawValue] {
                    let archBits = environment.arch == .x86 ? "32" : "64"
                    let classifier = nativeTemplate.replacingOccurrences(of: "${arch}", with: archBits)
                    if let nativeArtifact = library.downloads?.classifiers?[classifier] {
                        let nativeCoord = try MavenCoordinate(
                            rawValue: "\(coordinate.group):\(coordinate.artifact):\(coordinate.version):\(classifier)@\(coordinate.packaging)"
                        )
                        if seenKeys.insert(nativeCoord.deduplicationKey).inserted {
                            resolved.append(
                                ResolvedLibrary(
                                    coordinate: nativeCoord,
                                    relativePath: try validatedRelativePath(nativeArtifact.path ?? nativeCoord.relativePath),
                                    downloadURL: nativeArtifact.url,
                                    sha1: nativeArtifact.sha1,
                                    size: nativeArtifact.size,
                                    isNative: true,
                                    requiresExtraction: true,
                                    extractExcludes: library.extract?.exclude ?? []
                                )
                            )
                        }
                    }
                }
            }
        }

        return resolved
    }

    /// Rejects metadata-supplied library paths that could write outside `libraries/`.
    private static func validatedRelativePath(_ path: String) throws -> String {
        guard ArchivePathValidator.isSafeRelativePath(path) else {
            throw MinecraftError.unsafeArtifactPath(path)
        }
        return path
    }

    private static func validatePathComponent(_ name: String) throws {
        guard ArchivePathValidator.isSafePathComponent(name) else {
            throw MinecraftError.unsafeArtifactPath(name)
        }
    }

    private static func resolveRequiredJavaMajorVersion(chain: [MinecraftVersionMetadata]) -> Int {
        if let explicitMajor = chain.compactMap({ $0.javaVersion?.majorVersion }).first {
            return explicitMajor
        }

        // Heuristic fallback only for older releases missing `javaVersion`.
        let rootID = chain.last?.id ?? chain.first?.id ?? ""
        return inferredJavaMajorVersion(fromVersionID: rootID)
    }

    private static func inferredJavaMajorVersion(fromVersionID versionID: String) -> Int {
        let components = versionID
            .split(separator: ".")
            .compactMap { Int($0.prefix(while: \.isNumber)) }

        guard components.count >= 2 else {
            return 21
        }

        let major = components[0]
        let minor = components[1]
        let patch = components.count >= 3 ? components[2] : 0

        if major > 1 {
            return 21
        }
        if minor < 18 {
            return 8
        }
        if minor < 20 || (minor == 20 && patch < 5) {
            return 17
        }
        return 21
    }
}
