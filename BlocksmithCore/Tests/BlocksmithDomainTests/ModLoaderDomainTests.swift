import XCTest
@testable import BlocksmithDomain

final class ModLoaderDomainTests: XCTestCase {
    func testModLoaderRegistryResolvesRegisteredInstallersAndRejectsUnsupported() throws {
        let fabric = StubDomainInstaller(loaderType: .fabric)
        let quilt = StubDomainInstaller(loaderType: .quilt)
        let registry = ModLoaderRegistry(installers: [quilt, fabric])

        XCTAssertEqual(registry.supportedLoaders, [.fabric, .quilt])
        XCTAssertEqual(try registry.installer(for: .fabric).loaderType, .fabric)
        XCTAssertEqual(try registry.installer(for: .quilt).loaderType, .quilt)

        XCTAssertThrowsError(try registry.installer(for: .forge)) { error in
            XCTAssertEqual(error as? LoaderError, .unsupportedLoader(.forge))
        }
    }

    func testDownloadArtifactHandlesEmptyURLAsLocallyGenerated() throws {
        let localJSON = Data("""
        {
          "path": "net/minecraftforge/forge/1.21.4-54.0.20/forge-1.21.4-54.0.20-client.jar",
          "url": "",
          "sha1": "",
          "size": 0
        }
        """.utf8)
        let artifact = try JSONDecoder().decode(DownloadArtifact.self, from: localJSON)
        XCTAssertTrue(artifact.isLocallyGenerated)
        XCTAssertEqual(artifact.url, DownloadArtifact.localArtifactPlaceholderURL)
    }

    func testForgeProcessorResolverFiltersClientAndResolvesPlaceholders() throws {
        let profile = ForgeInstallProfile(
            spec: 1,
            profile: "forge",
            version: "1.21.4-54.0.20",
            minecraft: "1.21.4",
            json: "/version.json",
            libraries: [],
            data: [
                "MAPPINGS": SidedDataEntry(client: "[net.minecraft:mappings:1.21.4:tsrg@tsrg]"),
                "BINPATCH": SidedDataEntry(client: "/data/client.lzma", server: "/data/server.lzma"),
                "MERGED_EXTRA": SidedDataEntry(client: "'custom-arg'"),
            ],
            processors: [
                LoaderProcessor(
                    sides: ["client"],
                    jar: "net.minecraftforge:binarypatcher:1.1.1",
                    classpath: ["net.minecraftforge:srgutils:0.5.6"],
                    args: [
                        "--clean", "{MINECRAFT_JAR}",
                        "--apply", "{BINPATCH}",
                        "--mappings", "{MAPPINGS}",
                        "--tag", "{MERGED_EXTRA}",
                        "--side", "{SIDE}",
                        "--direct", "[com.example:tool:2.0]",
                    ]
                ),
                LoaderProcessor(
                    sides: ["server"],
                    jar: "net.minecraftforge:serveronly:1.0.0",
                    classpath: [],
                    args: ["--server"]
                ),
            ]
        )

        let clientJAR = URL(fileURLWithPath: "/tmp/store/versions/1.21.4/1.21.4.jar")
        let libsRoot = URL(fileURLWithPath: "/tmp/store/libraries", isDirectory: true)
        let installerDir = URL(fileURLWithPath: "/tmp/staging/installer", isDirectory: true)

        let invocations = try ForgeProcessorResolver.resolveClientProcessors(
            from: profile,
            clientJARURL: clientJAR,
            librariesRootURL: libsRoot,
            extractedInstallerDirectoryURL: installerDir
        )

        XCTAssertEqual(invocations.count, 1)
        let invocation = try XCTUnwrap(invocations.first)
        XCTAssertEqual(invocation.jarCoordinate.artifact, "binarypatcher")
        XCTAssertEqual(invocation.classpathCoordinates.map(\.artifact), ["srgutils"])
        XCTAssertEqual(invocation.arguments, [
            "--clean", "/tmp/store/versions/1.21.4/1.21.4.jar",
            "--apply", "/tmp/staging/installer/data/client.lzma",
            "--mappings", "/tmp/store/libraries/net/minecraft/mappings/1.21.4/mappings-1.21.4-tsrg.tsrg",
            "--tag", "custom-arg",
            "--side", "client",
            "--direct", "/tmp/store/libraries/com/example/tool/2.0/tool-2.0.jar",
        ])
        XCTAssertEqual(invocation.outputs, [:])
    }

    func testForgeProcessorResolverRejectsInstallerPathsThatEscapeExtractionDirectory() {
        let profile = ForgeInstallProfile(
            version: "1.21.4-forge-54.0.20",
            minecraft: "1.21.4",
            processors: [
                LoaderProcessor(
                    jar: "net.minecraftforge:installertools:1.4.2",
                    args: ["--apply", "/../../../Library/LaunchAgents/evil.plist"]
                ),
            ]
        )

        XCTAssertThrowsError(
            try ForgeProcessorResolver.resolveClientProcessors(
                from: profile,
                clientJARURL: URL(fileURLWithPath: "/tmp/store/versions/1.21.4/1.21.4.jar"),
                librariesRootURL: URL(fileURLWithPath: "/tmp/store/libraries", isDirectory: true),
                extractedInstallerDirectoryURL: URL(fileURLWithPath: "/tmp/staging/installer", isDirectory: true)
            )
        ) { error in
            XCTAssertEqual(error as? MinecraftError, .unsafeArtifactPath("/../../../Library/LaunchAgents/evil.plist"))
        }
    }

    func testForgeProcessorResolverRejectsOutputsOutsideInstallDirectoriesOrWithInvalidHashes() {
        let validHash = "'0123456789abcdef0123456789abcdef01234567'"
        let cases: [(outputs: [String: String], expected: MinecraftError)] = [
            (["'/etc/passwd'": validHash], .unsafeArtifactPath("/etc/passwd")),
            (["'/tmp/store/libraries-evil/x.jar'": validHash], .unsafeArtifactPath("/tmp/store/libraries-evil/x.jar")),
            (["'relative/output.jar'": validHash], .unsafeArtifactPath("relative/output.jar")),
            (
                ["[com.example:extra:1.0]": "'not-a-sha1'"],
                .invalidMetadata(
                    versionID: "1.21.4-forge-54.0.20",
                    reason: "Processor output [com.example:extra:1.0] declares an invalid SHA-1 \"not-a-sha1\"."
                )
            ),
        ]

        for testCase in cases {
            let profile = ForgeInstallProfile(
                version: "1.21.4-forge-54.0.20",
                minecraft: "1.21.4",
                processors: [
                    LoaderProcessor(jar: "net.minecraftforge:installertools:1.4.2", outputs: testCase.outputs),
                ]
            )
            XCTAssertThrowsError(
                try ForgeProcessorResolver.resolveClientProcessors(
                    from: profile,
                    clientJARURL: URL(fileURLWithPath: "/tmp/store/versions/1.21.4/1.21.4.jar"),
                    librariesRootURL: URL(fileURLWithPath: "/tmp/store/libraries", isDirectory: true),
                    extractedInstallerDirectoryURL: URL(fileURLWithPath: "/tmp/staging/installer", isDirectory: true)
                )
            ) { error in
                XCTAssertEqual(error as? MinecraftError, testCase.expected)
            }
        }
    }

    func testForgeProcessorResolverResolvesOutputPathsAndExpectedHashes() throws {
        let profile = ForgeInstallProfile(
            version: "1.21.4-forge-54.0.20",
            minecraft: "1.21.4",
            data: [
                "MC_SRG": SidedDataEntry(client: "[net.minecraft:client:1.21.4:srg]"),
                "MC_SRG_SHA": SidedDataEntry(client: "'ABCDEF0123456789ABCDEF0123456789ABCDEF01'"),
            ],
            processors: [
                LoaderProcessor(
                    jar: "net.minecraftforge:installertools:1.4.2",
                    args: ["--output", "{MC_SRG}"],
                    outputs: [
                        "{MC_SRG}": "{MC_SRG_SHA}",
                        "[com.example:extra:1.0]": "'0123456789abcdef0123456789abcdef01234567'",
                    ]
                ),
            ]
        )

        let invocations = try ForgeProcessorResolver.resolveClientProcessors(
            from: profile,
            clientJARURL: URL(fileURLWithPath: "/tmp/store/versions/1.21.4/1.21.4.jar"),
            librariesRootURL: URL(fileURLWithPath: "/tmp/store/libraries", isDirectory: true),
            extractedInstallerDirectoryURL: URL(fileURLWithPath: "/tmp/staging/installer", isDirectory: true)
        )

        XCTAssertEqual(invocations.first?.outputs, [
            "/tmp/store/libraries/net/minecraft/client/1.21.4/client-1.21.4-srg.jar": "abcdef0123456789abcdef0123456789abcdef01",
            "/tmp/store/libraries/com/example/extra/1.0/extra-1.0.jar": "0123456789abcdef0123456789abcdef01234567",
        ])
    }

    func testMergeInheritanceProfilesForFabricQuiltForgeAndNeoForge() throws {
        let vanillaParent = MinecraftVersionMetadata(
            id: "1.21.4",
            type: .release,
            mainClass: "net.minecraft.client.main.Main",
            arguments: VersionArguments(
                game: [.literal("--version"), .literal("${version_name}")],
                jvm: [.literal("-cp"), .literal("${classpath}")]
            ),
            libraries: [
                MinecraftLibrary(
                    name: "org.ow2.asm:asm:9.6",
                    downloads: LibraryDownloads(
                        artifact: DownloadArtifact(
                            path: "org/ow2/asm/asm/9.6/asm-9.6.jar",
                            sha1: "aaa",
                            size: 100,
                            url: URL(string: "https://libraries.minecraft.net/org/ow2/asm/asm/9.6/asm-9.6.jar")!
                        )
                    )
                ),
            ],
            downloads: VersionDownloads(
                client: DownloadArtifact(
                    sha1: "bbb",
                    size: 200,
                    url: URL(string: "https://piston-data.mojang.com/client.jar")!
                )
            ),
            assets: "19",
            javaVersion: JavaVersionRequirement(majorVersion: 21)
        )

        let fabricChild = MinecraftVersionMetadata(
            id: "fabric-loader-0.16.9-1.21.4",
            inheritsFrom: "1.21.4",
            mainClass: "net.fabricmc.loader.impl.launch.knot.KnotClient",
            arguments: VersionArguments(jvm: [.literal("-DFabricMcEmu=net.minecraft.client.main.Main")]),
            libraries: [
                MinecraftLibrary(name: "net.fabricmc:fabric-loader:0.16.9", url: URL(string: "https://maven.fabricmc.net/")!),
                MinecraftLibrary(name: "org.ow2.asm:asm:9.7.1", url: URL(string: "https://maven.fabricmc.net/")!),
            ]
        )
        let fabricMerged = try MinecraftVersionMerger.merge(chain: [fabricChild, vanillaParent])
        XCTAssertEqual(fabricMerged.baseGameVersionID, "1.21.4")
        XCTAssertEqual(fabricMerged.mainClass, "net.fabricmc.loader.impl.launch.knot.KnotClient")
        XCTAssertEqual(
            fabricMerged.libraries.first(where: { $0.coordinate.artifact == "asm" })?.coordinate.version,
            "9.7.1"
        )

        let quiltChild = MinecraftVersionMetadata(
            id: "quilt-loader-0.27.1-1.21.4",
            inheritsFrom: "1.21.4",
            mainClass: "org.quiltmc.loader.impl.launch.knot.KnotClient",
            libraries: [
                MinecraftLibrary(name: "org.quiltmc:quilt-loader:0.27.1", url: URL(string: "https://maven.quiltmc.org/repository/release/")!),
            ]
        )
        let quiltMerged = try MinecraftVersionMerger.merge(chain: [quiltChild, vanillaParent])
        XCTAssertEqual(quiltMerged.mainClass, "org.quiltmc.loader.impl.launch.knot.KnotClient")
        XCTAssertEqual(quiltMerged.baseGameVersionID, "1.21.4")

        let forgeData = Data("""
        {
          "id": "1.21.4-forge-54.0.20",
          "inheritsFrom": "1.21.4",
          "mainClass": "net.minecraftforge.bootstrap.ForgeBootstrap",
          "arguments": {
            "jvm": [
              "-DlibraryDirectory=${library_directory}",
              "-DclasspathSeparator=${classpath_separator}"
            ],
            "game": ["--fml.forgeVersion", "54.0.20"]
          },
          "libraries": [
            {
              "name": "net.minecraftforge:forge:1.21.4-54.0.20:universal",
              "downloads": {
                "artifact": {
                  "path": "net/minecraftforge/forge/1.21.4-54.0.20/forge-1.21.4-54.0.20-universal.jar",
                  "url": "",
                  "sha1": "",
                  "size": 0
                }
              }
            }
          ]
        }
        """.utf8)
        let forgeChild = try JSONDecoder().decode(MinecraftVersionMetadata.self, from: forgeData)
        let forgeMerged = try MinecraftVersionMerger.merge(chain: [forgeChild, vanillaParent])
        XCTAssertEqual(forgeMerged.mainClass, "net.minecraftforge.bootstrap.ForgeBootstrap")
        let forgeUniversal = try XCTUnwrap(forgeMerged.libraries.first(where: { $0.coordinate.artifact == "forge" }))
        XCTAssertTrue(forgeUniversal.isLocallyGenerated)

        let neoforgeChild = MinecraftVersionMetadata(
            id: "neoforge-21.4.80",
            inheritsFrom: "1.21.4",
            mainClass: "cpw.mods.bootstraplauncher.BootstrapLauncher",
            arguments: VersionArguments(game: [.literal("--fml.neoForgeVersion"), .literal("21.4.80")]),
            libraries: [
                MinecraftLibrary(
                    name: "net.neoforged:neoforge:21.4.80:universal",
                    url: URL(string: "https://maven.neoforged.net/releases/")!
                ),
            ]
        )
        let neoforgeMerged = try MinecraftVersionMerger.merge(chain: [neoforgeChild, vanillaParent])
        XCTAssertEqual(neoforgeMerged.mainClass, "cpw.mods.bootstraplauncher.BootstrapLauncher")
        XCTAssertEqual(neoforgeMerged.baseGameVersionID, "1.21.4")
    }
}

private struct StubDomainInstaller: ModLoaderInstalling {
    let loaderType: LoaderConfiguration.LoaderType

    func availableVersions(for minecraftVersion: String, forceRefresh: Bool) async throws -> [LoaderVersion] { [] }
    func prepareInstallation(for minecraftVersion: String, loaderVersion: String, stagingDirectoryURL: URL, forceRefresh: Bool) async throws -> LoaderPreparedInstallation {
        .vanilla
    }
}
