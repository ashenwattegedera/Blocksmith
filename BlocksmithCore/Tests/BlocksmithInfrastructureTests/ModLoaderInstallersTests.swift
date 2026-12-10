import XCTest
@testable import BlocksmithInfrastructure
@testable import BlocksmithDomain

final class ModLoaderInstallersTests: XCTestCase {
    private var tempRootURL: URL!

    override func setUpWithError() throws {
        tempRootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("BlocksmithLoaderTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRootURL, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRootURL {
            try? FileManager.default.removeItem(at: tempRootURL)
        }
    }

    func testVanillaInstallerReturnsEmptyVersionsAndVanillaPlan() async throws {
        let installer = VanillaInstaller()
        let versions = try await installer.availableVersions(for: "1.21.4", forceRefresh: false)
        XCTAssertTrue(versions.isEmpty)

        let prepared = try await installer.prepareInstallation(
            for: "1.21.4",
            loaderVersion: "",
            stagingDirectoryURL: tempRootURL,
            forceRefresh: false
        )
        XCTAssertEqual(prepared, .vanilla)
    }

    func testFabricInstallerFetchesVersionsAndProfileJSON() async throws {
        let httpClient = MockLoaderHTTPClient(routes: [
            .init(pathContains: "/v2/versions/loader/1.21.4/0.16.9/profile/json") { _ in
                HTTPResponse(
                    statusCode: 200,
                    data: Data("""
                    {
                      "id": "fabric-loader-0.16.9-1.21.4",
                      "inheritsFrom": "1.21.4",
                      "releaseTime": "2024-12-03T10:15:00+0000",
                      "type": "release",
                      "mainClass": "net.fabricmc.loader.impl.launch.knot.KnotClient",
                      "arguments": { "jvm": ["-DFabricMcEmu=net.minecraft.client.main.Main"] },
                      "libraries": [
                        { "name": "net.fabricmc:fabric-loader:0.16.9", "url": "https://maven.fabricmc.net/" }
                      ]
                    }
                    """.utf8)
                )
            },
            .init(pathContains: "/v2/versions/loader/1.21.4") { _ in
                HTTPResponse(
                    statusCode: 200,
                    data: Data("""
                    [
                      { "loader": { "version": "0.16.10-beta.1", "stable": false } },
                      { "loader": { "version": "0.16.9", "stable": true } },
                      { "loader": { "version": "0.16.8", "stable": true } }
                    ]
                    """.utf8)
                )
            },
        ])

        let installer = FabricInstaller(httpClient: httpClient, logger: LoaderTestSilentLogger())
        let versions = try await installer.availableVersions(for: "1.21.4", forceRefresh: false)
        XCTAssertEqual(versions.map(\.version), ["0.16.10-beta.1", "0.16.9", "0.16.8"])
        XCTAssertFalse(versions[0].isStable)
        XCTAssertFalse(versions[0].isRecommended)
        XCTAssertTrue(versions[1].isStable)
        XCTAssertTrue(versions[1].isRecommended)

        let prepared = try await installer.prepareInstallation(
            for: "1.21.4",
            loaderVersion: "0.16.9",
            stagingDirectoryURL: tempRootURL,
            forceRefresh: false
        )
        XCTAssertEqual(prepared.childMetadata?.mainClass, "net.fabricmc.loader.impl.launch.knot.KnotClient")
        XCTAssertEqual(prepared.childMetadata?.inheritsFrom, "1.21.4")
    }

    func testQuiltInstallerFetchesVersionsAndProfileJSON() async throws {
        let httpClient = MockLoaderHTTPClient(routes: [
            .init(pathContains: "/v3/versions/loader/1.21.4/0.27.1/profile/json") { _ in
                HTTPResponse(
                    statusCode: 200,
                    data: Data("""
                    {
                      "id": "quilt-loader-0.27.1-1.21.4",
                      "inheritsFrom": "1.21.4",
                      "type": "release",
                      "mainClass": "org.quiltmc.loader.impl.launch.knot.KnotClient",
                      "libraries": [
                        { "name": "org.quiltmc:quilt-loader:0.27.1", "url": "https://maven.quiltmc.org/repository/release/" }
                      ]
                    }
                    """.utf8)
                )
            },
            .init(pathContains: "/v3/versions/loader/1.21.4") { _ in
                HTTPResponse(
                    statusCode: 200,
                    data: Data("""
                    [
                      { "loader": { "version": "0.28.0-beta.2" } },
                      { "loader": { "version": "0.27.1" } }
                    ]
                    """.utf8)
                )
            },
        ])

        let installer = QuiltInstaller(httpClient: httpClient, logger: LoaderTestSilentLogger())
        let versions = try await installer.availableVersions(for: "1.21.4", forceRefresh: false)
        XCTAssertEqual(versions.count, 2)
        XCTAssertFalse(versions[0].isStable)
        XCTAssertTrue(versions[1].isStable)
        XCTAssertTrue(versions[1].isRecommended)

        let prepared = try await installer.prepareInstallation(
            for: "1.21.4",
            loaderVersion: "0.27.1",
            stagingDirectoryURL: tempRootURL,
            forceRefresh: false
        )
        XCTAssertEqual(prepared.childMetadata?.mainClass, "org.quiltmc.loader.impl.launch.knot.KnotClient")
    }

    func testForgeInstallerParsesMetadataExtractsInstallerAndExecutesClientProcessors() async throws {
        let processorJARData = try makeZIPArchiveData(entries: [
            ("META-INF/MANIFEST.MF", Data("Manifest-Version: 1.0\r\nMain-Class: net.minecraftforge.installertools.ConsoleTool\r\n".utf8)),
        ])

        let installerArchiveData = try makeZIPArchiveData(entries: [
            ("install_profile.json", Data("""
            {
              "spec": 1,
              "profile": "forge",
              "version": "1.21.4-forge-54.0.20",
              "minecraft": "1.21.4",
              "json": "/version.json",
              "libraries": [
                {
                  "name": "net.minecraftforge:installertools:1.4.2",
                  "downloads": {
                    "artifact": {
                      "path": "net/minecraftforge/installertools/1.4.2/installertools-1.4.2.jar",
                      "sha1": "abc",
                      "size": 100,
                      "url": "https://maven.minecraftforge.net/net/minecraftforge/installertools/1.4.2/installertools-1.4.2.jar"
                    }
                  }
                }
              ],
              "data": {
                "PATCHES": { "client": "/data/client.lzma", "server": "/data/server.lzma" }
              },
              "processors": [
                {
                  "sides": ["client"],
                  "jar": "net.minecraftforge:installertools:1.4.2",
                  "classpath": [],
                  "args": ["--task", "PATCH", "--target", "{MINECRAFT_JAR}", "--patch", "{PATCHES}"]
                },
                {
                  "sides": ["server"],
                  "jar": "net.minecraftforge:servertool:1.0.0",
                  "classpath": [],
                  "args": ["--server-only"]
                }
              ]
            }
            """.utf8)),
            ("version.json", Data("""
            {
              "id": "1.21.4-forge-54.0.20",
              "inheritsFrom": "1.21.4",
              "mainClass": "net.minecraftforge.bootstrap.ForgeBootstrap",
              "time": "2024-12-10T12:00:00",
              "libraries": [
                {
                  "name": "net.minecraftforge:forge:1.21.4-54.0.20:universal",
                  "downloads": {
                    "artifact": {
                      "path": "net/minecraftforge/forge/1.21.4-54.0.20/forge-1.21.4-54.0.20-universal.jar",
                      "url": ""
                    }
                  }
                }
              ]
            }
            """.utf8)),
            ("data/client.lzma", Data("lzma-bytes".utf8)),
            ("maven/net/minecraftforge/bundled/1.0/bundled-1.0.jar", Data("bundled-jar".utf8)),
        ])

        let httpClient = MockLoaderHTTPClient(routes: [
            .init(pathContains: "net/minecraftforge/forge/maven-metadata.xml") { _ in
                HTTPResponse(
                    statusCode: 200,
                    data: Data("""
                    <metadata><versioning><versions>
                      <version>1.21.4-54.0.19</version>
                      <version>1.21.4-54.0.20</version>
                      <version>1.20.4-49.0.30</version>
                    </versions></versioning></metadata>
                    """.utf8)
                )
            },
            .init(pathContains: "promotions_slim.json") { _ in
                HTTPResponse(
                    statusCode: 200,
                    data: Data(#"{"promos":{"1.21.4-recommended":"54.0.20"}}"#.utf8)
                )
            },
            .init(pathContains: "forge-1.21.4-54.0.20-installer.jar.sha1") { _ in
                HTTPResponse(statusCode: 200, data: Data(SHA1Digest.hex(of: installerArchiveData).utf8))
            },
            .init(pathContains: "forge-1.21.4-54.0.20-installer.jar") { _ in
                HTTPResponse(statusCode: 200, data: installerArchiveData)
            },
        ])

        let librariesRoot = tempRootURL.appendingPathComponent("libraries", isDirectory: true)
        let processorJARDest = librariesRoot.appendingPathComponent("net/minecraftforge/installertools/1.4.2/installertools-1.4.2.jar")
        try FileManager.default.createDirectory(at: processorJARDest.deletingLastPathComponent(), withIntermediateDirectories: true)
        try processorJARData.write(to: processorJARDest)

        let javaURL = URL(fileURLWithPath: "/Library/Java/temurin-21/bin/java")
        let runner = RecordingForgeSubprocessRunner(interceptJavaAt: javaURL)
        let installer = ForgeInstaller(
            httpClient: httpClient,
            javaResolver: StubLoaderJavaResolver(javaURL: javaURL),
            subprocessRunner: runner,
            logger: LoaderTestSilentLogger()
        )

        let versions = try await installer.availableVersions(for: "1.21.4", forceRefresh: false)
        XCTAssertEqual(versions.map(\.version), ["54.0.20", "54.0.19"])
        XCTAssertTrue(versions[0].isRecommended)

        let stagingDir = tempRootURL.appendingPathComponent("staging", isDirectory: true)
        let prepared = try await installer.prepareInstallation(
            for: "1.21.4",
            loaderVersion: "54.0.20",
            stagingDirectoryURL: stagingDir,
            forceRefresh: false
        )
        XCTAssertEqual(prepared.childMetadata?.mainClass, "net.minecraftforge.bootstrap.ForgeBootstrap")
        XCTAssertEqual(prepared.extraLibraries.map(\.coordinate.artifact), ["installertools"])

        let clientJARURL = tempRootURL.appendingPathComponent("versions/1.21.4/1.21.4.jar")
        try await installer.finalizeInstallation(
            prepared,
            clientJARURL: clientJARURL,
            librariesRootURL: librariesRoot,
            stagingDirectoryURL: stagingDir
        )

        // Bundled maven/ artifact should have been copied into librariesRoot.
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: librariesRoot.appendingPathComponent("net/minecraftforge/bundled/1.0/bundled-1.0.jar").path
            )
        )

        let recordedCalls = await runner.javaInvocations
        XCTAssertEqual(recordedCalls.count, 1)
        let args = try XCTUnwrap(recordedCalls.first?.arguments)
        XCTAssertTrue(args.contains("net.minecraftforge.installertools.ConsoleTool"))
        XCTAssertTrue(args.contains(clientJARURL.standardizedFileURL.path))
    }

    func testNeoForgeInstallerMapsMinecraftVersionsAndPreparesInstaller() async throws {
        XCTAssertEqual(NeoForgeInstaller.neoForgeVersionPrefix(for: "1.21.4"), "21.4.")
        XCTAssertEqual(NeoForgeInstaller.neoForgeVersionPrefix(for: "1.21"), "21.0.")
        XCTAssertNil(NeoForgeInstaller.neoForgeVersionPrefix(for: "1.19.4"))

        let installerArchiveData = try makeZIPArchiveData(entries: [
            ("install_profile.json", Data("""
            {
              "spec": 1,
              "profile": "NeoForge",
              "version": "neoforge-21.4.80",
              "minecraft": "1.21.4",
              "json": "/version.json",
              "libraries": [],
              "data": {},
              "processors": []
            }
            """.utf8)),
            ("version.json", Data("""
            {
              "id": "neoforge-21.4.80",
              "inheritsFrom": "1.21.4",
              "mainClass": "cpw.mods.bootstraplauncher.BootstrapLauncher",
              "libraries": [
                { "name": "net.neoforged:neoforge:21.4.80:universal", "url": "https://maven.neoforged.net/releases/" }
              ]
            }
            """.utf8)),
        ])

        let httpClient = MockLoaderHTTPClient(routes: [
            .init(pathContains: "net/neoforged/neoforge/maven-metadata.xml") { _ in
                HTTPResponse(
                    statusCode: 200,
                    data: Data("""
                    <metadata><versioning><versions>
                      <version>20.4.200</version>
                      <version>21.4.79</version>
                      <version>21.4.80</version>
                      <version>21.4.81-beta</version>
                    </versions></versioning></metadata>
                    """.utf8)
                )
            },
            .init(pathContains: "neoforge-21.4.80-installer.jar.sha1") { _ in
                // Maven checksum files may carry a trailing filename and newline.
                HTTPResponse(
                    statusCode: 200,
                    data: Data("\(SHA1Digest.hex(of: installerArchiveData).uppercased())  neoforge-21.4.80-installer.jar\n".utf8)
                )
            },
            .init(pathContains: "neoforge-21.4.80-installer.jar") { _ in
                HTTPResponse(statusCode: 200, data: installerArchiveData)
            },
        ])

        let installer = NeoForgeInstaller(
            httpClient: httpClient,
            javaResolver: StubLoaderJavaResolver(javaURL: URL(fileURLWithPath: "/usr/bin/java")),
            logger: LoaderTestSilentLogger()
        )

        let versions = try await installer.availableVersions(for: "1.21.4", forceRefresh: false)
        XCTAssertEqual(versions.map(\.version), ["21.4.81-beta", "21.4.80", "21.4.79"])
        XCTAssertFalse(versions[0].isStable)
        XCTAssertTrue(versions[1].isStable)
        XCTAssertTrue(versions[1].isRecommended)

        let prepared = try await installer.prepareInstallation(
            for: "1.21.4",
            loaderVersion: "21.4.80",
            stagingDirectoryURL: tempRootURL.appendingPathComponent("nf-staging", isDirectory: true),
            forceRefresh: false
        )
        XCTAssertEqual(prepared.childMetadata?.mainClass, "cpw.mods.bootstraplauncher.BootstrapLauncher")
    }

    func testForgeInstallerRejectsInstallerWhoseChecksumDoesNotMatch() async throws {
        let installerArchiveData = try makeMinimalForgeInstallerArchive(processorsJSON: "[]")
        let installer = makeMinimalForgeInstaller(
            installerArchiveData: installerArchiveData,
            checksumResponse: HTTPResponse(statusCode: 200, data: Data(String(repeating: "0", count: 40).utf8))
        )
        let stagingDir = tempRootURL.appendingPathComponent("staging", isDirectory: true)

        do {
            _ = try await installer.prepareInstallation(
                for: "1.21.4",
                loaderVersion: "54.0.20",
                stagingDirectoryURL: stagingDir,
                forceRefresh: false
            )
            XCTFail("Expected an integrity failure for a tampered installer")
        } catch LoaderError.integrityCheckFailed(let loader, let artifact, _) {
            XCTAssertEqual(loader, .forge)
            XCTAssertEqual(artifact, "forge-1.21.4-54.0.20-installer.jar")
        }

        XCTAssertFalse(
            FileManager.default.fileExists(atPath: stagingDir.appendingPathComponent("installer").path),
            "A tampered installer must never be extracted."
        )
    }

    func testForgeInstallerFailsClosedWhenPublishedChecksumIsMissing() async throws {
        let installerArchiveData = try makeMinimalForgeInstallerArchive(processorsJSON: "[]")
        let installer = makeMinimalForgeInstaller(
            installerArchiveData: installerArchiveData,
            checksumResponse: HTTPResponse(statusCode: 404, data: Data())
        )

        do {
            _ = try await installer.prepareInstallation(
                for: "1.21.4",
                loaderVersion: "54.0.20",
                stagingDirectoryURL: tempRootURL.appendingPathComponent("staging", isDirectory: true),
                forceRefresh: false
            )
            XCTFail("Expected an integrity failure when no checksum is published")
        } catch LoaderError.integrityCheckFailed(_, _, let reason) {
            XCTAssertTrue(reason.contains("404"))
        }
    }

    func testForgeProcessorOutputsAreVerifiedAfterExecution() async throws {
        let librariesRoot = tempRootURL.appendingPathComponent("libraries", isDirectory: true)
        let outputRelativePath = "net/minecraft/client/1.21.4/client-1.21.4-srg.jar"
        let outputURL = librariesRoot.appendingPathComponent(outputRelativePath)
        let expectedOutput = Data("patched-client".utf8)
        let processorsJSON = """
        [
          {
            "jar": "net.minecraftforge:installertools:1.4.2",
            "classpath": [],
            "args": ["--output", "[net.minecraft:client:1.21.4:srg]"],
            "outputs": { "[net.minecraft:client:1.21.4:srg]": "'\(SHA1Digest.hex(of: expectedOutput))'" }
          }
        ]
        """
        let installerArchiveData = try makeMinimalForgeInstallerArchive(processorsJSON: processorsJSON)
        let installer = makeMinimalForgeInstaller(
            installerArchiveData: installerArchiveData,
            checksumResponse: HTTPResponse(statusCode: 200, data: Data(SHA1Digest.hex(of: installerArchiveData).utf8))
        )
        try writeProcessorJAR(into: librariesRoot)

        let stagingDir = tempRootURL.appendingPathComponent("staging", isDirectory: true)
        let prepared = try await installer.prepareInstallation(
            for: "1.21.4",
            loaderVersion: "54.0.20",
            stagingDirectoryURL: stagingDir,
            forceRefresh: false
        )
        let clientJARURL = tempRootURL.appendingPathComponent("versions/1.21.4/1.21.4.jar")

        // The stub processor produces nothing, so verification must fail.
        do {
            try await installer.finalizeInstallation(
                prepared,
                clientJARURL: clientJARURL,
                librariesRootURL: librariesRoot,
                stagingDirectoryURL: stagingDir
            )
            XCTFail("Expected missing processor output to fail verification")
        } catch LoaderError.integrityCheckFailed(_, let artifact, _) {
            XCTAssertEqual(artifact, "client-1.21.4-srg.jar")
        }

        // A wrong output is rejected.
        try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("corrupted".utf8).write(to: outputURL)
        do {
            try await installer.finalizeInstallation(
                prepared,
                clientJARURL: clientJARURL,
                librariesRootURL: librariesRoot,
                stagingDirectoryURL: stagingDir
            )
            XCTFail("Expected a mismatched processor output to fail verification")
        } catch LoaderError.integrityCheckFailed(_, _, let reason) {
            XCTAssertTrue(reason.contains("expected SHA-1"))
        }

        // The expected output passes.
        try expectedOutput.write(to: outputURL)
        try await installer.finalizeInstallation(
            prepared,
            clientJARURL: clientJARURL,
            librariesRootURL: librariesRoot,
            stagingDirectoryURL: stagingDir
        )
    }

    func testParseSHA1ChecksumFileAcceptsMavenFormatsAndRejectsMalformedContent() {
        let digest = "da39a3ee5e6b4b0d3255bfef95601890afd80709"
        XCTAssertEqual(ForgeInstallerSupport.parseSHA1ChecksumFile(Data(digest.utf8)), digest)
        XCTAssertEqual(ForgeInstallerSupport.parseSHA1ChecksumFile(Data("\(digest.uppercased())  file.jar\n".utf8)), digest)
        XCTAssertNil(ForgeInstallerSupport.parseSHA1ChecksumFile(Data()))
        XCTAssertNil(ForgeInstallerSupport.parseSHA1ChecksumFile(Data("not-a-digest".utf8)))
        XCTAssertNil(ForgeInstallerSupport.parseSHA1ChecksumFile(Data(String(repeating: "z", count: 40).utf8)))
    }

    // MARK: - Helpers

    private func makeMinimalForgeInstallerArchive(processorsJSON: String) throws -> Data {
        try makeZIPArchiveData(entries: [
            ("install_profile.json", Data("""
            {
              "spec": 1,
              "profile": "forge",
              "version": "1.21.4-forge-54.0.20",
              "minecraft": "1.21.4",
              "json": "/version.json",
              "libraries": [],
              "data": {},
              "processors": \(processorsJSON)
            }
            """.utf8)),
            ("version.json", Data("""
            {
              "id": "1.21.4-forge-54.0.20",
              "inheritsFrom": "1.21.4",
              "mainClass": "net.minecraftforge.bootstrap.ForgeBootstrap",
              "libraries": []
            }
            """.utf8)),
        ])
    }

    private func makeMinimalForgeInstaller(
        installerArchiveData: Data,
        checksumResponse: HTTPResponse
    ) -> ForgeInstaller {
        let httpClient = MockLoaderHTTPClient(routes: [
            .init(pathContains: "forge-1.21.4-54.0.20-installer.jar.sha1") { _ in checksumResponse },
            .init(pathContains: "forge-1.21.4-54.0.20-installer.jar") { _ in
                HTTPResponse(statusCode: 200, data: installerArchiveData)
            },
        ])
        let javaURL = URL(fileURLWithPath: "/Library/Java/temurin-21/bin/java")
        return ForgeInstaller(
            httpClient: httpClient,
            javaResolver: StubLoaderJavaResolver(javaURL: javaURL),
            subprocessRunner: RecordingForgeSubprocessRunner(interceptJavaAt: javaURL),
            logger: LoaderTestSilentLogger()
        )
    }

    private func writeProcessorJAR(into librariesRoot: URL) throws {
        let processorJARData = try makeZIPArchiveData(entries: [
            ("META-INF/MANIFEST.MF", Data("Manifest-Version: 1.0\r\nMain-Class: net.minecraftforge.installertools.ConsoleTool\r\n".utf8)),
        ])
        let destination = librariesRoot.appendingPathComponent("net/minecraftforge/installertools/1.4.2/installertools-1.4.2.jar")
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try processorJARData.write(to: destination)
    }

    private func makeZIPArchiveData(entries: [(String, Data)]) throws -> Data {
        let workDir = tempRootURL.appendingPathComponent("zipwork-\(UUID().uuidString)", isDirectory: true)
        let archiveURL = tempRootURL.appendingPathComponent("archive-\(UUID().uuidString).jar", isDirectory: false)
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)

        for (relativePath, content) in entries {
            let fileURL = workDir.appendingPathComponent(relativePath, isDirectory: false)
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: fileURL)
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = workDir
        process.arguments = ["-q", "-r", archiveURL.path] + entries.map(\.0)
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        return try Data(contentsOf: archiveURL)
    }
}

private final class MockLoaderHTTPClient: HTTPClient, @unchecked Sendable {
    struct Route: @unchecked Sendable {
        let pathContains: String
        let handler: (HTTPRequest) throws -> HTTPResponse
    }

    private let routes: [Route]

    init(routes: [Route]) {
        self.routes = routes
    }

    func data(for request: HTTPRequest) async throws -> HTTPResponse {
        for route in routes where request.url.absoluteString.contains(route.pathContains) {
            return try route.handler(request)
        }
        return HTTPResponse(statusCode: 404, data: Data())
    }
}

private actor RecordingForgeSubprocessRunner: SubprocessRunning {
    struct Invocation: Sendable {
        let executableURL: URL
        let arguments: [String]
    }

    private let realRunner = FoundationSubprocessRunner()
    private let interceptedJavaURL: URL
    private(set) var javaInvocations: [Invocation] = []

    init(interceptJavaAt javaURL: URL) {
        self.interceptedJavaURL = javaURL.standardizedFileURL
    }

    func run(
        executableURL: URL,
        arguments: [String]
    ) async throws -> SubprocessOutput {
        try await run(executableURL: executableURL, arguments: arguments, workingDirectoryURL: nil)
    }

    func run(
        executableURL: URL,
        arguments: [String],
        workingDirectoryURL: URL?
    ) async throws -> SubprocessOutput {
        if executableURL.standardizedFileURL == interceptedJavaURL {
            javaInvocations.append(Invocation(executableURL: executableURL, arguments: arguments))
            return SubprocessOutput(exitCode: 0, stdout: "OK", stderr: "")
        }
        return try await realRunner.run(
            executableURL: executableURL,
            arguments: arguments,
            workingDirectoryURL: workingDirectoryURL
        )
    }
}

private struct StubLoaderJavaResolver: JavaRuntimeResolving {
    let javaURL: URL

    func discoverRuntimes() async throws -> [JavaRuntime] { [] }
    func inspectRuntime(at executableURL: URL) async throws -> JavaRuntime {
        JavaRuntime(
            executableURL: javaURL,
            homeURL: javaURL.deletingLastPathComponent().deletingLastPathComponent(),
            versionString: "21.0.5",
            majorVersion: 21,
            vendor: "Eclipse Adoptium",
            architecture: .arm64
        )
    }
    func resolveRuntime(requiredMajorVersion: Int, overridePath: URL?) async throws -> JavaRuntime {
        try await inspectRuntime(at: javaURL)
    }
}

private struct LoaderTestSilentLogger: AppLogging {
    func debug(_ message: String, category: LogCategory) {}
    func info(_ message: String, category: LogCategory) {}
    func warning(_ message: String, category: LogCategory) {}
    func error(_ message: String, category: LogCategory) {}
}
