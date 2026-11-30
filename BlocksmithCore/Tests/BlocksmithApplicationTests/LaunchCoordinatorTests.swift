import XCTest
@testable import BlocksmithApplication
@testable import BlocksmithDomain

final class LaunchCoordinatorTests: XCTestCase {
    func testLaunchAssemblesCommandUpdatesLastPlayedAndStartsProcess() async throws {
        let instance = MinecraftInstance(name: "Playable 1.21.4", gameVersion: "1.21.4")
        let instanceRepo = MockLaunchInstanceRepository(initial: [instance])
        let settingsRepo = MockLaunchSettingsRepository(settings: .default)
        let resolvedVersion = makeResolvedVersion()
        let runtime = makeRuntime()

        let existingPaths: Set<String> = [
            "/tmp/store/libraries/com/example/lib/1.0/lib-1.0.jar",
            "/tmp/store/versions/1.21.4/1.21.4.jar",
        ]
        let processManager = MockJavaProcessManager()
        let coordinator = LaunchCoordinator(
            instanceRepository: instanceRepo,
            settingsRepository: settingsRepo,
            versionResolver: MockLaunchVersionResolver(resolved: resolvedVersion),
            javaResolver: MockJavaResolver(runtime: runtime),
            artifactPaths: MockArtifactPaths(rootPath: "/tmp/store"),
            launchFilesystem: MockLaunchFilesystem(rootPath: "/tmp/store", existingPaths: existingPaths),
            processManager: processManager,
            logger: LaunchSilentLogger()
        )

        let stream = try await coordinator.launch(instanceID: instance.id)
        var events: [ProcessEvent] = []
        for await event in stream {
            events.append(event)
        }

        XCTAssertEqual(events.count, 3)
        let startedCommand = await processManager.lastCommand
        XCTAssertEqual(startedCommand?.executableURL.path, runtime.executableURL.path)
        XCTAssertTrue(startedCommand?.arguments.contains("-XstartOnFirstThread") == true)
        XCTAssertTrue(
            startedCommand?.arguments.contains(
                "/tmp/store/libraries/com/example/lib/1.0/lib-1.0.jar:/tmp/store/versions/1.21.4/1.21.4.jar"
            ) == true
        )

        let updatedInstance = try await instanceRepo.loadInstance(id: instance.id)
        XCTAssertNotNil(updatedInstance.lastPlayedAt)
    }

    func testLaunchFailsWhenClientJAROrLibraryIsMissing() async throws {
        let instance = MinecraftInstance(name: "Uninstalled 1.21.4", gameVersion: "1.21.4")
        let coordinatorMissingClient = LaunchCoordinator(
            instanceRepository: MockLaunchInstanceRepository(initial: [instance]),
            settingsRepository: MockLaunchSettingsRepository(settings: .default),
            versionResolver: MockLaunchVersionResolver(resolved: makeResolvedVersion()),
            javaResolver: MockJavaResolver(runtime: makeRuntime()),
            artifactPaths: MockArtifactPaths(rootPath: "/tmp/store"),
            launchFilesystem: MockLaunchFilesystem(
                rootPath: "/tmp/store",
                existingPaths: ["/tmp/store/libraries/com/example/lib/1.0/lib-1.0.jar"]
            ),
            processManager: MockJavaProcessManager(),
            logger: LaunchSilentLogger()
        )

        do {
            _ = try await coordinatorMissingClient.launch(instanceID: instance.id)
            XCTFail("Expected missingClientJAR")
        } catch let error as LaunchError {
            XCTAssertEqual(error, .missingClientJAR(path: "/tmp/store/versions/1.21.4/1.21.4.jar"))
        }

        let coordinatorMissingLibrary = LaunchCoordinator(
            instanceRepository: MockLaunchInstanceRepository(initial: [instance]),
            settingsRepository: MockLaunchSettingsRepository(settings: .default),
            versionResolver: MockLaunchVersionResolver(resolved: makeResolvedVersion()),
            javaResolver: MockJavaResolver(runtime: makeRuntime()),
            artifactPaths: MockArtifactPaths(rootPath: "/tmp/store"),
            launchFilesystem: MockLaunchFilesystem(
                rootPath: "/tmp/store",
                existingPaths: ["/tmp/store/versions/1.21.4/1.21.4.jar"]
            ),
            processManager: MockJavaProcessManager(),
            logger: LaunchSilentLogger()
        )

        do {
            _ = try await coordinatorMissingLibrary.launch(instanceID: instance.id)
            XCTFail("Expected missingLibrary")
        } catch let error as LaunchError {
            XCTAssertEqual(error, .missingLibrary(path: "/tmp/store/libraries/com/example/lib/1.0/lib-1.0.jar"))
        }
    }

    func testDeleteInstanceRejectsWhileInstanceIsRunning() async throws {
        let instance = MinecraftInstance(name: "Active Game", gameVersion: "1.21.4")
        let instanceRepo = MockLaunchInstanceRepository(initial: [instance])
        let checker = StaticRunningChecker(runningIDs: [instance.id])
        let coordinator = InstanceCoordinator(
            repository: instanceRepo,
            settingsRepository: MockLaunchSettingsRepository(settings: .default),
            runningProcessChecker: checker,
            logger: LaunchSilentLogger()
        )

        do {
            try await coordinator.deleteInstance(id: instance.id)
            XCTFail("Expected instanceCurrentlyRunning")
        } catch let error as InstanceError {
            XCTAssertEqual(error, .instanceCurrentlyRunning(instance.id))
        }

        // Still present in repository
        let remaining = try await instanceRepo.listInstances()
        XCTAssertEqual(remaining.map(\.id), [instance.id])
    }

    // MARK: - Helpers

    private func makeResolvedVersion() -> ResolvedMinecraftVersion {
        let libCoord = try! MavenCoordinate(rawValue: "com.example:lib:1.0")
        let library = ResolvedLibrary(
            coordinate: libCoord,
            relativePath: "com/example/lib/1.0/lib-1.0.jar",
            downloadURL: URL(string: "https://example.test/lib-1.0.jar")!
        )
        return ResolvedMinecraftVersion(
            id: "1.21.4",
            inheritanceChain: ["1.21.4"],
            mainClass: "net.minecraft.client.main.Main",
            clientDownload: nil,
            assetIndex: nil,
            assetsID: "19",
            requiredJavaMajorVersion: 21,
            libraries: [library],
            jvmArguments: [.literal("-cp"), .literal("${classpath}")],
            gameArguments: [.literal("--version"), .literal("${version_name}")],
            legacyMinecraftArguments: nil,
            environment: .macOSAppleSilicon
        )
    }

    private func makeRuntime() -> JavaRuntime {
        JavaRuntime(
            executableURL: URL(fileURLWithPath: "/Library/Java/temurin-21/bin/java"),
            homeURL: URL(fileURLWithPath: "/Library/Java/temurin-21"),
            versionString: "21.0.5",
            majorVersion: 21,
            vendor: "Eclipse Adoptium",
            architecture: .arm64
        )
    }
}

private actor MockLaunchInstanceRepository: InstanceRepository {
    private var storage: [UUID: MinecraftInstance]

    init(initial: [MinecraftInstance]) {
        self.storage = Dictionary(uniqueKeysWithValues: initial.map { ($0.id, $0) })
    }

    func listInstances() async throws -> [MinecraftInstance] {
        Array(storage.values)
    }

    func loadInstance(id: UUID) async throws -> MinecraftInstance {
        guard let item = storage[id] else { throw InstanceError.notFound(id) }
        return item
    }

    func saveInstance(_ instance: MinecraftInstance) async throws {
        storage[instance.id] = instance
    }

    func cloneInstance(sourceID: UUID, clonedInstance: MinecraftInstance) async throws {
        guard storage[sourceID] != nil else { throw InstanceError.notFound(sourceID) }
        storage[clonedInstance.id] = clonedInstance
    }

    func deleteInstance(id: UUID) async throws {
        storage.removeValue(forKey: id)
    }

    nonisolated func gameDirectoryURL(for instance: MinecraftInstance) -> URL {
        URL(fileURLWithPath: "/tmp/store/instances/\(instance.id.uuidString)/minecraft")
    }
}

private actor MockLaunchSettingsRepository: SettingsRepository {
    var settings: LauncherSettings

    init(settings: LauncherSettings) {
        self.settings = settings
    }

    nonisolated var storageRootURL: URL {
        URL(fileURLWithPath: "/tmp/store")
    }

    func loadSettings() async throws -> LauncherSettings { settings }
    func saveSettings(_ newSettings: LauncherSettings) async throws { settings = newSettings }
}

private struct MockLaunchVersionResolver: MinecraftVersionResolving {
    let resolved: ResolvedMinecraftVersion

    func listAvailableVersions(forceRefresh: Bool) async throws -> VersionManifest {
        VersionManifest(latest: VersionManifest.Latest(release: resolved.id, snapshot: resolved.id), versions: [])
    }

    func resolveVersion(
        id: String,
        in environment: EvaluationEnvironment,
        forceRefresh: Bool
    ) async throws -> ResolvedMinecraftVersion {
        resolved
    }

    func resolveProfile(
        _ metadata: MinecraftVersionMetadata,
        in environment: EvaluationEnvironment,
        forceRefresh: Bool
    ) async throws -> ResolvedMinecraftVersion {
        resolved
    }

    func fetchAssetIndex(for resolved: ResolvedMinecraftVersion) async throws -> AssetIndex? {
        nil
    }
}

private struct MockJavaResolver: JavaRuntimeResolving {
    let runtime: JavaRuntime

    func discoverRuntimes() async throws -> [JavaRuntime] { [runtime] }
    func inspectRuntime(at executableURL: URL) async throws -> JavaRuntime { runtime }
    func resolveRuntime(requiredMajorVersion: Int, overridePath: URL?) async throws -> JavaRuntime { runtime }
}

private struct MockArtifactPaths: ArtifactPathResolving {
    let rootPath: String

    func clientJARURL(versionID: String) -> URL {
        URL(fileURLWithPath: "\(rootPath)/versions/\(versionID)/\(versionID).jar")
    }

    func libraryURL(relativePath: String) -> URL {
        URL(fileURLWithPath: "\(rootPath)/libraries/\(relativePath)")
    }

    func assetObjectURL(relativeObjectPath: String) -> URL {
        URL(fileURLWithPath: "\(rootPath)/assets/objects/\(relativeObjectPath)")
    }

    func instanceResolvedProfileURL(instanceID: UUID) -> URL {
        URL(fileURLWithPath: "\(rootPath)/instances/\(instanceID.uuidString)/metadata/resolved_version.json")
    }
}

private struct MockLaunchFilesystem: LaunchFilesystemPreparing {
    let rootPath: String
    let existingPaths: Set<String>

    var assetsRootURL: URL { URL(fileURLWithPath: "\(rootPath)/assets") }
    var librariesRootURL: URL { URL(fileURLWithPath: "\(rootPath)/libraries") }

    func nativesDirectoryURL(for instanceID: UUID, versionID: String) -> URL {
        URL(fileURLWithPath: "\(rootPath)/instances/\(instanceID.uuidString)/natives/\(versionID)")
    }

    func instanceLogsDirectoryURL(for instanceID: UUID) -> URL {
        URL(fileURLWithPath: "\(rootPath)/instances/\(instanceID.uuidString)/logs")
    }

    func fileExists(at url: URL) -> Bool {
        existingPaths.contains(url.standardizedFileURL.path)
    }

    func prepareLaunchDirectories(
        gameDirectoryURL: URL,
        nativesDirectoryURL: URL,
        logsDirectoryURL: URL
    ) async throws {}
}

private actor MockJavaProcessManager: JavaProcessManaging {
    private(set) var lastCommand: LaunchCommand?

    func isRunning(instanceID: UUID) async -> Bool { false }

    func runningInstances() async -> [RunningProcessInfo] { [] }

    func terminate(instanceID: UUID, force: Bool) async throws {}

    func start(
        command: LaunchCommand,
        logDirectoryURL: URL,
        retainedLogFiles: Int
    ) async throws -> AsyncStream<ProcessEvent> {
        lastCommand = command
        let now = Date()
        return AsyncStream { continuation in
            continuation.yield(.started(instanceID: command.instanceID, processIdentifier: 4242, timestamp: now))
            continuation.yield(.output(instanceID: command.instanceID, stream: .stdout, line: "Mock launch", timestamp: now))
            continuation.yield(.exited(instanceID: command.instanceID, exitCode: 0, crashReportURL: nil, timestamp: now))
            continuation.finish()
        }
    }
}

private struct StaticRunningChecker: RunningProcessChecking {
    let runningIDs: Set<UUID>
    func isRunning(instanceID: UUID) async -> Bool {
        runningIDs.contains(instanceID)
    }
}

private struct LaunchSilentLogger: AppLogging {
    func debug(_ message: String, category: LogCategory) {}
    func info(_ message: String, category: LogCategory) {}
    func warning(_ message: String, category: LogCategory) {}
    func error(_ message: String, category: LogCategory) {}
}
