import XCTest
@testable import BlocksmithDomain
@testable import BlocksmithApplication
@testable import BlocksmithInfrastructure

final class LaunchPipelineIntegrationTests: XCTestCase {
    private var tempRootURL: URL!
    private var paths: StoragePaths!

    override func setUp() {
        super.setUp()
        tempRootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("BlocksmithLaunchIntegration-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempRootURL, withIntermediateDirectories: true)
        paths = StoragePaths(rootURL: tempRootURL)
    }

    override func tearDown() {
        if let tempRootURL {
            try? FileManager.default.removeItem(at: tempRootURL)
        }
        super.tearDown()
    }

    func testEndToEndInstallAndLaunchVanillaInstanceWithMockJavaExecutable() async throws {
        let fixtures = Self.makeFixtures()
        let logger = IntegrationSilentLogger()
        let httpClient = IntegrationHTTPClient(routes: fixtures.routes)

        let instanceRepo = FileInstanceRepository(paths: paths)
        let settingsRepo = FileSettingsRepository(paths: paths)
        let mojangClient = MojangAPIClient(httpClient: httpClient, paths: paths, logger: logger)
        let versionResolver = MinecraftVersionResolutionCoordinator(metadataProvider: mojangClient, logger: logger)
        let downloader = DownloadEngine(
            httpClient: httpClient,
            paths: paths,
            logger: logger,
            baseRetryDelayNanoseconds: 1_000_000
        )
        let maintenance = StorageMaintenance(paths: paths, logger: logger)

        let installer = InstallationCoordinator(
            versionResolver: versionResolver,
            downloader: downloader,
            instanceRepository: instanceRepo,
            settingsRepository: settingsRepo,
            artifactPaths: maintenance,
            stagingManager: maintenance,
            logger: logger
        )

        // Create a temporary executable mock-Java script that behaves like OpenJDK 21.
        let mockJavaURL = tempRootURL.appendingPathComponent("mock-java", isDirectory: false)
        let scriptBody = """
        #!/usr/bin/env python3
        import json, sys
        if sys.argv[1:] == ["-version"]:
            print('openjdk version "21.0.5" 2024-10-15 LTS', file=sys.stderr, flush=True)
            print('OpenJDK Runtime Environment Temurin-21.0.5+11 (aarch64)', file=sys.stderr, flush=True)
            sys.exit(0)
        print("ARGS:" + json.dumps(sys.argv[1:]), flush=True)
        print("[main/INFO]: Sound engine started", flush=True)
        print("[main/WARN]: Demo telemetry disabled", file=sys.stderr, flush=True)
        sys.exit(0)
        """
        try Data(scriptBody.utf8).write(to: mockJavaURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mockJavaURL.path)

        let instance = MinecraftInstance(
            name: "E2E Vanilla 1.21.4",
            gameVersion: "1.21.4",
            javaPath: mockJavaURL,
            minimumMemoryMB: 512,
            maximumMemoryMB: 2048
        )

        _ = try await installer.installAndWait(instance: instance)

        let javaDetector = JavaRuntimeDetector(logger: logger)
        let processManager = JavaProcessManager(logger: logger)
        let launchCoordinator = LaunchCoordinator(
            instanceRepository: instanceRepo,
            settingsRepository: settingsRepo,
            versionResolver: versionResolver,
            javaResolver: javaDetector,
            artifactPaths: maintenance,
            launchFilesystem: maintenance,
            processManager: processManager,
            logger: logger
        )

        let testPlayer = LaunchPlayerProfile(
            playerName: "TestSteve",
            uuid: "069a79f444e94726a5befca90e38aaf5",
            accessToken: "test-mc-access-token",
            userType: "msa",
            xuid: "2535412345678901"
        )
        let eventStream = try await launchCoordinator.launch(instanceID: instance.id, player: testPlayer)

        var sawStart = false
        var stdoutLines: [String] = []
        var stderrLines: [String] = []
        var exitCode: Int32?

        for await event in eventStream {
            switch event {
            case .started:
                sawStart = true
            case .output(_, .stdout, let line, _):
                stdoutLines.append(line)
            case .output(_, .stderr, let line, _):
                stderrLines.append(line)
            case .output(_, .system, _, _):
                break
            case .exited(_, let code, let crashURL, _):
                exitCode = code
                XCTAssertNil(crashURL)
            }
        }

        XCTAssertTrue(sawStart)
        XCTAssertEqual(exitCode, 0)
        XCTAssertEqual(stderrLines, ["[main/WARN]: Demo telemetry disabled"])

        let argsLine = try XCTUnwrap(stdoutLines.first { $0.hasPrefix("ARGS:") })
        let argsJSON = Data(argsLine.dropFirst("ARGS:".count).utf8)
        let launchedArgs = try JSONDecoder().decode([String].self, from: argsJSON)

        XCTAssertTrue(launchedArgs.contains("-Xms512m"))
        XCTAssertTrue(launchedArgs.contains("-Xmx2048m"))
        XCTAssertTrue(launchedArgs.contains("-XstartOnFirstThread"))
        XCTAssertTrue(launchedArgs.contains("net.minecraft.client.main.Main"))
        XCTAssertTrue(launchedArgs.contains("--version"))
        XCTAssertTrue(launchedArgs.contains("1.21.4"))

        let cpIndex = try XCTUnwrap(launchedArgs.firstIndex(of: "-cp"))
        let classpathValue = launchedArgs[cpIndex + 1]
        XCTAssertTrue(classpathValue.contains("1.21.4.jar"))
        XCTAssertTrue(classpathValue.contains("arm-lib-1.0.0.jar"))

        // Persisted lastPlayedAt must be populated and rotating launch log created.
        let reloadedInstance = try await instanceRepo.loadInstance(id: instance.id)
        XCTAssertNotNil(reloadedInstance.lastPlayedAt)

        let logsDir = paths.instanceLogsDirectory(for: instance.id)
        let logFiles = try FileManager.default.contentsOfDirectory(at: logsDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "log" }
        XCTAssertEqual(logFiles.count, 1)
        let logText = try String(contentsOf: logFiles[0], encoding: .utf8)
        XCTAssertTrue(logText.contains("[main/INFO]: Sound engine started"))
        XCTAssertTrue(logText.contains("Process exited with status code 0"))
    }

    // MARK: - Fixtures

    private struct Fixtures {
        let routes: [URL: HTTPResponse]
    }

    private static func makeFixtures() -> Fixtures {
        let clientData = Data("client-jar".utf8)
        let clientSHA1 = SHA1Digest.hex(of: clientData)
        let clientURL = URL(string: "https://example.test/e2e/1.21.4.jar")!

        let armLibData = Data("arm-lib".utf8)
        let armLibSHA1 = SHA1Digest.hex(of: armLibData)
        let armLibURL = URL(string: "https://example.test/e2e/arm-lib-1.0.0.jar")!

        let assetData = Data(#"{"menu":"Menu"}"#.utf8)
        let assetSHA1 = SHA1Digest.hex(of: assetData)
        let assetURL = URL(string: "https://resources.download.minecraft.net/\(assetSHA1.prefix(2))/\(assetSHA1)")!

        let assetIndexData = """
        {
          "objects": {
            "minecraft/lang/en_us.json": {
              "hash": "\(assetSHA1)",
              "size": \(assetData.count)
            }
          }
        }
        """.data(using: .utf8)!
        let assetIndexSHA1 = SHA1Digest.hex(of: assetIndexData)
        let assetIndexURL = URL(string: "https://example.test/e2e/19.json")!

        let versionData = """
        {
          "id": "1.21.4",
          "type": "release",
          "mainClass": "net.minecraft.client.main.Main",
          "javaVersion": { "component": "java-runtime-delta", "majorVersion": 21 },
          "assetIndex": {
            "id": "19",
            "sha1": "\(assetIndexSHA1)",
            "size": \(assetIndexData.count),
            "url": "\(assetIndexURL.absoluteString)"
          },
          "assets": "19",
          "downloads": {
            "client": {
              "sha1": "\(clientSHA1)",
              "size": \(clientData.count),
              "url": "\(clientURL.absoluteString)"
            }
          },
          "libraries": [
            {
              "name": "com.example:arm-lib:1.0.0",
              "downloads": {
                "artifact": {
                  "path": "com/example/arm-lib/1.0.0/arm-lib-1.0.0.jar",
                  "sha1": "\(armLibSHA1)",
                  "size": \(armLibData.count),
                  "url": "\(armLibURL.absoluteString)"
                }
              }
            }
          ],
          "arguments": {
            "jvm": ["-Djava.library.path=${natives_directory}", "-cp", "${classpath}"],
            "game": ["--username", "${auth_player_name}", "--version", "${version_name}", "--gameDir", "${game_directory}"]
          }
        }
        """.data(using: .utf8)!
        let versionSHA1 = SHA1Digest.hex(of: versionData)
        let versionURL = URL(string: "https://example.test/e2e/1.21.4.json")!

        let manifestData = """
        {
          "latest": { "release": "1.21.4", "snapshot": "1.21.4" },
          "versions": [
            {
              "id": "1.21.4",
              "type": "release",
              "url": "\(versionURL.absoluteString)",
              "time": "2024-12-03T10:12:57+00:00",
              "releaseTime": "2024-12-03T10:12:57+00:00",
              "sha1": "\(versionSHA1)"
            }
          ]
        }
        """.data(using: .utf8)!

        return Fixtures(routes: [
            MojangAPIClient.defaultManifestURL: HTTPResponse(statusCode: 200, data: manifestData),
            versionURL: HTTPResponse(statusCode: 200, data: versionData),
            assetIndexURL: HTTPResponse(statusCode: 200, data: assetIndexData),
            clientURL: HTTPResponse(statusCode: 200, data: clientData),
            armLibURL: HTTPResponse(statusCode: 200, data: armLibData),
            assetURL: HTTPResponse(statusCode: 200, data: assetData),
        ])
    }
}

private actor IntegrationHTTPClient: HTTPClient {
    let routes: [URL: HTTPResponse]
    init(routes: [URL: HTTPResponse]) { self.routes = routes }

    func data(for request: HTTPRequest) async throws -> HTTPResponse {
        routes[request.url] ?? HTTPResponse(statusCode: 404, data: Data())
    }
}

private struct IntegrationSilentLogger: AppLogging, Sendable {
    func debug(_ message: String, category: LogCategory) {}
    func info(_ message: String, category: LogCategory) {}
    func warning(_ message: String, category: LogCategory) {}
    func error(_ message: String, category: LogCategory) {}
}
