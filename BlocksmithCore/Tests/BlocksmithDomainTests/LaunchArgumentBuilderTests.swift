import XCTest
@testable import BlocksmithDomain

final class LaunchArgumentBuilderTests: XCTestCase {
    func testBuildsModernLaunchCommandWithRulesPlaceholdersAndDeduplicatedFirstThread() throws {
        let instance = MinecraftInstance(
            name: "Fabric 1.21.4",
            gameVersion: "1.21.4",
            minimumMemoryMB: 1024,
            maximumMemoryMB: 4096,
            jvmArguments: ["-XX:+UseG1GC", "-XstartOnFirstThread"],
            gameArguments: ["--quickPlaySingleplayer", "SurvivalWorld"]
        )

        let resolved = ResolvedMinecraftVersion(
            id: "1.21.4",
            inheritanceChain: ["1.21.4"],
            mainClass: "net.minecraft.client.main.Main",
            clientDownload: nil,
            assetIndex: AssetIndexReference(
                id: "19",
                sha1: "abc",
                size: 10,
                url: URL(string: "https://example.test/19.json")!
            ),
            assetsID: "19",
            requiredJavaMajorVersion: 21,
            libraries: [],
            jvmArguments: [
                .conditional(
                    rules: [MinecraftRule(action: .allow, os: MinecraftRule.OSRequirement(name: "osx"))],
                    values: ["-XstartOnFirstThread"]
                ),
                .conditional(
                    rules: [MinecraftRule(action: .allow, os: MinecraftRule.OSRequirement(name: "windows"))],
                    values: ["-XX:HeapDumpPath=MojangTricksIntelDriversForPerformance_javaw.exe_minecraft.exe.heapdump"]
                ),
                .literal("-Djava.library.path=${natives_directory}"),
                .literal("-Dminecraft.launcher.brand=${launcher_name}"),
                .literal("-Dminecraft.launcher.version=${launcher_version}"),
                .literal("-cp"),
                .literal("${classpath}"),
            ],
            gameArguments: [
                .literal("--username"),
                .literal("${auth_player_name}"),
                .literal("--version"),
                .literal("${version_name}"),
                .literal("--gameDir"),
                .literal("${game_directory}"),
                .literal("--assetsDir"),
                .literal("${assets_root}"),
                .literal("--assetIndex"),
                .literal("${assets_index_name}"),
                .literal("--uuid"),
                .literal("${auth_uuid}"),
                .literal("--accessToken"),
                .literal("${auth_access_token}"),
                .conditional(
                    rules: [MinecraftRule(action: .allow, features: ["has_custom_resolution": true])],
                    values: ["--width", "${resolution_width}", "--height", "${resolution_height}"]
                ),
                .conditional(
                    rules: [MinecraftRule(action: .allow, features: ["is_demo_user": true])],
                    values: ["--demo"]
                ),
            ],
            legacyMinecraftArguments: nil,
            environment: .macOSAppleSilicon
        )

        let runtime = JavaRuntime(
            executableURL: URL(fileURLWithPath: "/Library/Java/temurin-21/Contents/Home/bin/java"),
            homeURL: URL(fileURLWithPath: "/Library/Java/temurin-21/Contents/Home"),
            versionString: "21.0.5",
            majorVersion: 21,
            vendor: "Eclipse Adoptium",
            architecture: .arm64
        )

        let player = LaunchPlayerProfile(
            playerName: "Steve",
            uuid: "1234567890abcdef1234567890abcdef",
            accessToken: "secret-minecraft-jwt-token",
            userType: "msa"
        )

        let context = LaunchContext(
            instance: instance,
            resolvedVersion: resolved,
            javaRuntime: runtime,
            player: player,
            gameDirectoryURL: URL(fileURLWithPath: "/tmp/blocksmith/instances/game"),
            assetsRootURL: URL(fileURLWithPath: "/tmp/blocksmith/assets"),
            librariesRootURL: URL(fileURLWithPath: "/tmp/blocksmith/libraries"),
            nativesDirectoryURL: URL(fileURLWithPath: "/tmp/blocksmith/natives"),
            classpathEntries: [
                URL(fileURLWithPath: "/tmp/blocksmith/libraries/guava.jar"),
                URL(fileURLWithPath: "/tmp/blocksmith/versions/1.21.4/1.21.4.jar"),
            ],
            customResolution: WindowResolution(width: 1920, height: 1080),
            isDemoUser: false
        )

        let command = try LaunchArgumentBuilder.build(context: context)

        // Memory flags, single -XstartOnFirstThread (no duplicate injected), Windows rule omitted
        XCTAssertEqual(command.arguments[0], "-Xms1024m")
        XCTAssertEqual(command.arguments[1], "-Xmx4096m")
        XCTAssertFalse(command.arguments.contains { $0.contains("HeapDumpPath") })

        // Verify placeholders substituted
        XCTAssertTrue(command.arguments.contains("-Djava.library.path=/tmp/blocksmith/natives"))
        XCTAssertTrue(command.arguments.contains("-Dminecraft.launcher.brand=Blocksmith"))
        XCTAssertTrue(command.arguments.contains("/tmp/blocksmith/libraries/guava.jar:/tmp/blocksmith/versions/1.21.4/1.21.4.jar"))
        XCTAssertTrue(command.arguments.contains("-XX:+UseG1GC"))

        // Main class separates JVM args from game args
        let mainClassIndex = try XCTUnwrap(command.arguments.firstIndex(of: "net.minecraft.client.main.Main"))
        let useG1GCIndex = try XCTUnwrap(command.arguments.firstIndex(of: "-XX:+UseG1GC"))
        XCTAssertLessThan(useG1GCIndex, mainClassIndex)

        let gameSlice = Array(command.arguments[(mainClassIndex + 1)...])
        XCTAssertTrue(gameSlice.contains("Steve"))
        XCTAssertTrue(gameSlice.contains("/tmp/blocksmith/instances/game"))
        XCTAssertTrue(gameSlice.contains("secret-minecraft-jwt-token"))
        XCTAssertTrue(gameSlice.contains("1920"))
        XCTAssertTrue(gameSlice.contains("1080"))
        XCTAssertFalse(gameSlice.contains("--demo"))
        XCTAssertTrue(gameSlice.suffix(2) == ["--quickPlaySingleplayer", "SurvivalWorld"])

        // Redacted arguments must mask access tokens
        let redacted = command.redactedArguments
        XCTAssertFalse(redacted.contains("secret-minecraft-jwt-token"))
        let tokenFlagIndex = try XCTUnwrap(redacted.firstIndex(of: "--accessToken"))
        XCTAssertEqual(redacted[tokenFlagIndex + 1], "[REDACTED]")
    }

    func testBuildsLegacyPre113CommandFromMinecraftArguments() throws {
        let instance = MinecraftInstance(name: "Legacy 1.12.2", gameVersion: "1.12.2")
        let resolved = ResolvedMinecraftVersion(
            id: "1.12.2",
            inheritanceChain: ["1.12.2"],
            mainClass: "net.minecraft.client.main.Main",
            clientDownload: nil,
            assetIndex: AssetIndexReference(
                id: "1.12",
                sha1: "abc",
                size: 10,
                url: URL(string: "https://example.test/1.12.json")!
            ),
            assetsID: "1.12",
            requiredJavaMajorVersion: 8,
            libraries: [],
            jvmArguments: [],
            gameArguments: [],
            legacyMinecraftArguments: "--username ${auth_player_name} --version ${version_name} --gameDir ${game_directory} --assetsDir ${game_assets} --assetIndex ${assets_index_name} --userProperties ${user_properties}",
            environment: .macOSAppleSilicon
        )
        let runtime = JavaRuntime(
            executableURL: URL(fileURLWithPath: "/jdk8/bin/java"),
            homeURL: URL(fileURLWithPath: "/jdk8"),
            versionString: "1.8.0_432",
            majorVersion: 8,
            vendor: "Amazon Corretto",
            architecture: .arm64
        )
        let context = LaunchContext(
            instance: instance,
            resolvedVersion: resolved,
            javaRuntime: runtime,
            player: LaunchPlayerProfile(
                playerName: "LegacyTester",
                uuid: "1234567890abcdef1234567890abcdef",
                accessToken: "legacy-test-token",
                userType: "msa"
            ),
            gameDirectoryURL: URL(fileURLWithPath: "/tmp/legacy/game"),
            assetsRootURL: URL(fileURLWithPath: "/tmp/legacy/assets"),
            librariesRootURL: URL(fileURLWithPath: "/tmp/legacy/libraries"),
            nativesDirectoryURL: URL(fileURLWithPath: "/tmp/legacy/natives"),
            classpathEntries: [URL(fileURLWithPath: "/tmp/legacy/1.12.2.jar")]
        )

        let command = try LaunchArgumentBuilder.build(context: context)

        XCTAssertTrue(command.arguments.contains("-XstartOnFirstThread"))
        XCTAssertTrue(command.arguments.contains("-Djava.library.path=/tmp/legacy/natives"))
        XCTAssertTrue(command.arguments.contains("-cp"))
        XCTAssertTrue(command.arguments.contains("/tmp/legacy/1.12.2.jar"))
        XCTAssertTrue(command.arguments.contains("/tmp/legacy/assets"))
        XCTAssertTrue(command.arguments.contains("{}"))
    }
}
