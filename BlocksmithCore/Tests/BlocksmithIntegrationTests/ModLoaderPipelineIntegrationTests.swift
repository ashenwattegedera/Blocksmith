import CryptoKit
import XCTest
@testable import BlocksmithDomain
@testable import BlocksmithApplication
@testable import BlocksmithInfrastructure

final class ModLoaderPipelineIntegrationTests: XCTestCase {
    private var tempRootURL: URL!
    private var paths: StoragePaths!

    override func setUp() {
        super.setUp()
        tempRootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("BlocksmithModLoaderIntegration-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempRootURL, withIntermediateDirectories: true)
        paths = StoragePaths(rootURL: tempRootURL)
    }

    override func tearDown() {
        if let tempRootURL {
            try? FileManager.default.removeItem(at: tempRootURL)
        }
        super.tearDown()
    }

    func testEndToEndInstallAndLaunchFabricInstanceWithMockJavaExecutable() async throws {
        let clientData = Data("mock-vanilla-client-jar".utf8)
        let vanillaLibData = Data("mock-vanilla-lib-jar".utf8)
        let fabricLibData = Data("mock-fabric-loader-jar".utf8)
        let assetData = Data("{\"hello\":\"world\"}".utf8)
        let assetHash = sha1Hex(assetData)

        let assetIndexJSON = Data("""
        {
          "objects": {
            "minecraft/lang/en_us.json": { "hash": "\(assetHash)", "size": \(assetData.count) }
          }
        }
        """.utf8)

        let vanillaVersionJSON = Data("""
        {
          "id": "1.21.4",
          "type": "release",
          "time": "2024-12-03T10:15:00+00:00",
          "releaseTime": "2024-12-03T10:15:00+00:00",
          "mainClass": "net.minecraft.client.main.Main",
          "assets": "19",
          "assetIndex": {
            "id": "19",
            "sha1": "\(sha1Hex(assetIndexJSON))",
            "size": \(assetIndexJSON.count),
            "totalSize": \(assetData.count),
            "url": "https://launchermeta.mojang.com/assets/19.json"
          },
          "downloads": {
            "client": {
              "sha1": "\(sha1Hex(clientData))",
              "size": \(clientData.count),
              "url": "https://piston-data.mojang.com/1.21.4.jar"
            }
          },
          "javaVersion": { "component": "java-runtime-delta", "majorVersion": 21 },
          "libraries": [
            {
              "name": "com.example:vanilla-lib:1.0.0",
              "downloads": {
                "artifact": {
                  "path": "com/example/vanilla-lib/1.0.0/vanilla-lib-1.0.0.jar",
                  "sha1": "\(sha1Hex(vanillaLibData))",
                  "size": \(vanillaLibData.count),
                  "url": "https://libraries.minecraft.net/com/example/vanilla-lib/1.0.0/vanilla-lib-1.0.0.jar"
                }
              }
            }
          ],
          "arguments": {
            "jvm": ["-Djava.library.path=${natives_directory}", "-cp", "${classpath}"],
            "game": ["--username", "${auth_player_name}", "--version", "${version_name}"]
          }
        }
        """.utf8)

        let manifestJSON = Data("""
        {
          "latest": { "release": "1.21.4", "snapshot": "1.21.4" },
          "versions": [
            {
              "id": "1.21.4",
              "type": "release",
              "url": "https://piston-meta.mojang.com/versions/1.21.4.json",
              "time": "2024-12-03T10:15:00+00:00",
              "releaseTime": "2024-12-03T10:15:00+00:00",
              "sha1": "\(sha1Hex(vanillaVersionJSON))",
              "complianceLevel": 1
            }
          ]
        }
        """.utf8)

        let fabricProfileJSON = Data("""
        {
          "id": "fabric-loader-0.16.9-1.21.4",
          "inheritsFrom": "1.21.4",
          "type": "release",
          "mainClass": "net.fabricmc.loader.impl.launch.knot.KnotClient",
          "arguments": {
            "jvm": ["-DFabricMcEmu=net.minecraft.client.main.Main"]
          },
          "libraries": [
            {
              "name": "net.fabricmc:fabric-loader:0.16.9",
              "url": "https://maven.fabricmc.net/"
            }
          ]
        }
        """.utf8)

        let httpClient = FabricIntegrationHTTPClient(routes: [
            "version_manifest_v2.json": HTTPResponse(statusCode: 200, data: manifestJSON),
            "versions/1.21.4.json": HTTPResponse(statusCode: 200, data: vanillaVersionJSON),
            "assets/19.json": HTTPResponse(statusCode: 200, data: assetIndexJSON),
            "1.21.4.jar": HTTPResponse(statusCode: 200, data: clientData),
            "vanilla-lib-1.0.0.jar": HTTPResponse(statusCode: 200, data: vanillaLibData),
            "fabric-loader-0.16.9.jar": HTTPResponse(statusCode: 200, data: fabricLibData),
            "v2/versions/loader/1.21.4/0.16.9/profile/json": HTTPResponse(statusCode: 200, data: fabricProfileJSON),
            assetHash: HTTPResponse(statusCode: 200, data: assetData),
        ])

        let logger = FabricIntegrationLogger()
        let instanceRepo = FileInstanceRepository(paths: paths)
        let settingsRepo = FileSettingsRepository(paths: paths)
        let mojangClient = MojangAPIClient(httpClient: httpClient, paths: paths, logger: logger)
        let versionResolver = MinecraftVersionResolutionCoordinator(metadataProvider: mojangClient, logger: logger)
        let downloader = DownloadEngine(httpClient: httpClient, paths: paths, logger: logger, baseRetryDelayNanoseconds: 1_000_000)
        let maintenance = StorageMaintenance(paths: paths, logger: logger)
        let loaderRegistry = ModLoaderRegistry(installers: [
            VanillaInstaller(),
            FabricInstaller(httpClient: httpClient, logger: logger),
        ])

        let installer = InstallationCoordinator(
            versionResolver: versionResolver,
            downloader: downloader,
            instanceRepository: instanceRepo,
            settingsRepository: settingsRepo,
            artifactPaths: maintenance,
            stagingManager: maintenance,
            loaderRegistry: loaderRegistry,
            logger: logger
        )

        let mockJavaURL = tempRootURL.appendingPathComponent("mock-java", isDirectory: false)
        let scriptBody = """
        #!/usr/bin/env python3
        import json, sys
        if sys.argv[1:] == ["-version"]:
            print('openjdk version "21.0.5" 2024-10-15 LTS', file=sys.stderr, flush=True)
            sys.exit(0)
        print("ARGS:" + json.dumps(sys.argv[1:]), flush=True)
        sys.exit(0)
        """
        try Data(scriptBody.utf8).write(to: mockJavaURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mockJavaURL.path)

        let instance = MinecraftInstance(
            name: "E2E Fabric 1.21.4",
            gameVersion: "1.21.4",
            loader: LoaderConfiguration(type: .fabric, version: "0.16.9"),
            javaPath: mockJavaURL
        )

        let resolved = try await installer.installAndWait(instance: instance)
        XCTAssertEqual(resolved.mainClass, "net.fabricmc.loader.impl.launch.knot.KnotClient")
        XCTAssertEqual(resolved.baseGameVersionID, "1.21.4")
        XCTAssertTrue(FileManager.default.fileExists(atPath: maintenance.clientJARURL(versionID: "1.21.4").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: maintenance.instanceLoaderProfileURL(instanceID: instance.id).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: maintenance.instanceResolvedProfileURL(instanceID: instance.id).path))

        let launchCoordinator = LaunchCoordinator(
            instanceRepository: instanceRepo,
            settingsRepository: settingsRepo,
            versionResolver: versionResolver,
            javaResolver: JavaRuntimeDetector(logger: logger),
            artifactPaths: maintenance,
            launchFilesystem: maintenance,
            processManager: JavaProcessManager(logger: logger),
            logger: logger
        )

        let testPlayer = LaunchPlayerProfile(
            playerName: "TestSteve",
            uuid: "069a79f444e94726a5befca90e38aaf5",
            accessToken: "test-mc-access-token",
            userType: "msa",
            xuid: "2535412345678901"
        )
        let stream = try await launchCoordinator.launch(instanceID: instance.id, player: testPlayer)
        var stdoutLines: [String] = []
        var exitCode: Int32?
        for await event in stream {
            switch event {
            case .output(_, .stdout, let line, _):
                stdoutLines.append(line)
            case .exited(_, let code, _, _):
                exitCode = code
            default:
                break
            }
        }

        XCTAssertEqual(exitCode, 0)
        let argsLine = try XCTUnwrap(stdoutLines.first { $0.hasPrefix("ARGS:") })
        let args = try JSONDecoder().decode([String].self, from: Data(argsLine.dropFirst("ARGS:".count).utf8))
        XCTAssertTrue(args.contains("net.fabricmc.loader.impl.launch.knot.KnotClient"))
        XCTAssertTrue(args.contains("-DFabricMcEmu=net.minecraft.client.main.Main"))
        let cpIndex = try XCTUnwrap(args.firstIndex(of: "-cp"))
        let classpath = args[cpIndex + 1]
        XCTAssertTrue(classpath.contains("fabric-loader-0.16.9.jar"))
        XCTAssertTrue(classpath.contains("vanilla-lib-1.0.0.jar"))
        XCTAssertTrue(classpath.contains("versions/1.21.4/1.21.4.jar"))
    }

    private func sha1Hex(_ data: Data) -> String {
        Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

private struct FabricIntegrationHTTPClient: HTTPClient {
    let routes: [String: HTTPResponse]

    func data(for request: HTTPRequest) async throws -> HTTPResponse {
        for (needle, response) in routes where request.url.absoluteString.contains(needle) {
            return response
        }
        return HTTPResponse(statusCode: 404, data: Data())
    }
}

private struct FabricIntegrationLogger: AppLogging {
    func debug(_ message: String, category: LogCategory) {}
    func info(_ message: String, category: LogCategory) {}
    func warning(_ message: String, category: LogCategory) {}
    func error(_ message: String, category: LogCategory) {}
}
