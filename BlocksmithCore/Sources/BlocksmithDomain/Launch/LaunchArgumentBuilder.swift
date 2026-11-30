import Foundation

/// Pure argument-array assembler translating Mojang/loader metadata + instance configuration into a `LaunchCommand`.
public enum LaunchArgumentBuilder: Sendable {
    /// Builds a direct argument array (`[String]`) with Mojang rule evaluation and `${placeholder}` substitution.
    public static func build(context: LaunchContext) throws -> LaunchCommand {
        let mainClass = context.resolvedVersion.mainClass.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !mainClass.isEmpty else {
            throw LaunchError.missingMainClass(versionID: context.resolvedVersion.id)
        }

        var mergedFeatures = context.resolvedVersion.environment.features
        mergedFeatures["is_demo_user"] = context.isDemoUser
        mergedFeatures["has_custom_resolution"] = (context.customResolution != nil)
        mergedFeatures["has_quick_plays_support"] = false

        let evaluationEnvironment = EvaluationEnvironment(
            os: context.resolvedVersion.environment.os,
            arch: context.resolvedVersion.environment.arch,
            osVersion: context.resolvedVersion.environment.osVersion,
            features: mergedFeatures
        )

        let substitutions = buildSubstitutions(context: context)

        // 1. JVM memory allocation & metadata JVM arguments
        var jvmArgs: [String] = [
            "-Xms\(context.instance.minimumMemoryMB)m",
            "-Xmx\(context.instance.maximumMemoryMB)m",
        ]

        let rawMetadataJVMArgs: [String] = if !context.resolvedVersion.jvmArguments.isEmpty {
            context.resolvedVersion.jvmArguments.flatMap { $0.evaluate(in: evaluationEnvironment) }
        } else {
            // Pre-1.13 legacy Mojang manifests lack an `arguments.jvm` array.
            [
                "-Djava.library.path=${natives_directory}",
                "-cp",
                "${classpath}",
            ]
        }

        let userJVMArgs = context.instance.jvmArguments
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if evaluationEnvironment.os == .osx,
           !rawMetadataJVMArgs.contains("-XstartOnFirstThread"),
           !userJVMArgs.contains("-XstartOnFirstThread") {
            jvmArgs.append("-XstartOnFirstThread")
        }

        jvmArgs.append(contentsOf: rawMetadataJVMArgs)
        jvmArgs.append(contentsOf: userJVMArgs)
        let resolvedJVMArgs = jvmArgs.map { substitutePlaceholders(in: $0, with: substitutions) }

        // 2. Game arguments (modern rule-guarded list or legacy whitespace-split string)
        var rawGameArgs: [String] = []
        if !context.resolvedVersion.gameArguments.isEmpty {
            rawGameArgs = context.resolvedVersion.gameArguments.flatMap { $0.evaluate(in: evaluationEnvironment) }
        } else if let legacy = context.resolvedVersion.legacyMinecraftArguments {
            rawGameArgs = legacy
                .split(whereSeparator: \.isWhitespace)
                .map(String.init)
        }

        if let resolution = context.customResolution, !rawGameArgs.contains("--width") {
            rawGameArgs.append(contentsOf: ["--width", String(resolution.width), "--height", String(resolution.height)])
        }

        let userGameArgs = context.instance.gameArguments
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        rawGameArgs.append(contentsOf: userGameArgs)

        let resolvedGameArgs = rawGameArgs.map { substitutePlaceholders(in: $0, with: substitutions) }

        return LaunchCommand(
            instanceID: context.instance.id,
            executableURL: context.javaRuntime.executableURL,
            arguments: resolvedJVMArgs + [mainClass] + resolvedGameArgs,
            workingDirectoryURL: context.gameDirectoryURL,
            nativesDirectoryURL: context.nativesDirectoryURL,
            javaRuntime: context.javaRuntime,
            resolvedVersionID: context.resolvedVersion.id
        )
    }

    private static func buildSubstitutions(context: LaunchContext) -> [String: String] {
        let assetsIndexName = context.resolvedVersion.assetsID
            ?? context.resolvedVersion.assetIndex?.id
            ?? "legacy"
        let classpathString = context.classpathEntries
            .map { $0.standardizedFileURL.path }
            .joined(separator: ":")

        var map: [String: String] = [
            "${auth_player_name}": context.player.playerName,
            "${version_name}": context.resolvedVersion.id,
            "${game_directory}": context.gameDirectoryURL.standardizedFileURL.path,
            "${assets_root}": context.assetsRootURL.standardizedFileURL.path,
            "${game_assets}": context.assetsRootURL.standardizedFileURL.path,
            "${assets_index_name}": assetsIndexName,
            "${auth_uuid}": context.player.uuid,
            "${auth_access_token}": context.player.accessToken,
            "${auth_session}": context.player.accessToken,
            "${user_type}": context.player.userType,
            "${user_properties}": "{}",
            "${version_type}": context.versionType,
            "${natives_directory}": context.nativesDirectoryURL.standardizedFileURL.path,
            "${launcher_name}": context.launcherName,
            "${launcher_version}": context.launcherVersion,
            "${classpath}": classpathString,
            "${classpath_separator}": ":",
            "${library_directory}": context.librariesRootURL.standardizedFileURL.path,
            "${clientid}": context.player.clientID,
            "${auth_xuid}": context.player.xuid,
        ]

        if let resolution = context.customResolution {
            map["${resolution_width}"] = String(resolution.width)
            map["${resolution_height}"] = String(resolution.height)
        }

        return map
    }

    private static func substitutePlaceholders(in token: String, with substitutions: [String: String]) -> String {
        guard token.contains("${") else { return token }
        var output = token
        for (placeholder, replacement) in substitutions where output.contains(placeholder) {
            output = output.replacingOccurrences(of: placeholder, with: replacement)
        }
        return output
    }
}
