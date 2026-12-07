import XCTest
@testable import BlocksmithDomain

final class MinecraftVersionMergerTests: XCTestCase {
    func testMergesInheritedProfileWithDeduplicationAndArgumentOrder() throws {
        let parent = MinecraftVersionMetadata(
            id: "1.21.4",
            mainClass: "net.minecraft.client.main.Main",
            arguments: VersionArguments(
                game: [.literal("--username"), .literal("${auth_player_name}")],
                jvm: [.literal("-cp"), .literal("${classpath}")]
            ),
            libraries: [
                MinecraftLibrary(
                    name: "com.google.guava:guava:33.3.1-jre",
                    downloads: LibraryDownloads(
                        artifact: DownloadArtifact(
                            path: "com/google/guava/guava/33.3.1-jre/guava-33.3.1-jre.jar",
                            sha1: "parent",
                            size: 10,
                            url: URL(string: "https://libraries.minecraft.net/com/google/guava/guava/33.3.1-jre/guava-33.3.1-jre.jar")!
                        )
                    )
                ),
                MinecraftLibrary(
                    name: "org.lwjgl:lwjgl:3.3.3:natives-windows",
                    rules: [MinecraftRule(action: .allow, os: .init(name: "windows"))]
                ),
                MinecraftLibrary(
                    name: "org.lwjgl:lwjgl:3.3.3:natives-macos-arm64",
                    rules: [MinecraftRule(action: .allow, os: .init(name: "osx", arch: "arm64"))]
                ),
            ],
            downloads: VersionDownloads(
                client: DownloadArtifact(
                    sha1: "clientsha",
                    size: 100,
                    url: URL(string: "https://example.com/client.jar")!
                )
            ),
            javaVersion: JavaVersionRequirement(component: "java-runtime-delta", majorVersion: 21)
        )

        let child = MinecraftVersionMetadata(
            id: "fabric-loader-0.16.9-1.21.4",
            inheritsFrom: "1.21.4",
            mainClass: "net.fabricmc.loader.impl.launch.knot.KnotClient",
            arguments: VersionArguments(
                jvm: [.literal("-DFabricMcEmu=net.minecraft.client.main.Main")]
            ),
            libraries: [
                MinecraftLibrary(
                    name: "com.google.guava:guava:33.4.0-jre",
                    url: URL(string: "https://maven.fabricmc.net/")!
                ),
                MinecraftLibrary(
                    name: "net.fabricmc:fabric-loader:0.16.9",
                    url: URL(string: "https://maven.fabricmc.net/")!
                ),
            ]
        )

        let resolved = try MinecraftVersionMerger.merge(chain: [child, parent], in: .macOSAppleSilicon)

        XCTAssertEqual(resolved.id, "fabric-loader-0.16.9-1.21.4")
        XCTAssertEqual(resolved.inheritanceChain, ["fabric-loader-0.16.9-1.21.4", "1.21.4"])
        XCTAssertEqual(resolved.mainClass, "net.fabricmc.loader.impl.launch.knot.KnotClient")
        XCTAssertEqual(resolved.requiredJavaMajorVersion, 21)
        XCTAssertEqual(resolved.clientDownload?.sha1, "clientsha")

        // Child guava 33.4.0-jre must override parent 33.3.1-jre, and windows native is excluded.
        let guava = resolved.libraries.filter { $0.coordinate.artifact == "guava" }
        XCTAssertEqual(guava.count, 1)
        XCTAssertEqual(guava.first?.coordinate.version, "33.4.0-jre")
        XCTAssertEqual(
            guava.first?.downloadURL.absoluteString,
            "https://maven.fabricmc.net/com/google/guava/guava/33.4.0-jre/guava-33.4.0-jre.jar"
        )
        XCTAssertFalse(resolved.libraries.contains { $0.coordinate.classifier == "natives-windows" })
        XCTAssertTrue(resolved.libraries.contains { $0.coordinate.classifier == "natives-macos-arm64" && $0.isNative })

        // Parent JVM args precede child JVM args.
        XCTAssertEqual(
            resolved.jvmArguments,
            [.literal("-cp"), .literal("${classpath}"), .literal("-DFabricMcEmu=net.minecraft.client.main.Main")]
        )
    }

    func testLegacyJavaInferenceAndNativesClassifier() throws {
        let legacy = MinecraftVersionMetadata(
            id: "1.12.2",
            mainClass: "net.minecraft.client.main.Main",
            minecraftArguments: "--username ${auth_player_name}",
            libraries: [
                MinecraftLibrary(
                    name: "org.lwjgl.lwjgl:lwjgl-platform:2.9.4",
                    downloads: LibraryDownloads(
                        classifiers: [
                            "natives-osx": DownloadArtifact(
                                path: "org/lwjgl/lwjgl/lwjgl-platform/2.9.4/lwjgl-platform-2.9.4-natives-osx.jar",
                                sha1: "osxsha",
                                size: 42,
                                url: URL(string: "https://libraries.minecraft.net/natives-osx.jar")!
                            ),
                        ]
                    ),
                    natives: ["osx": "natives-osx"],
                    extract: LibraryExtractRules(exclude: ["META-INF/"])
                ),
            ]
        )

        let resolved = try MinecraftVersionMerger.merge(chain: [legacy], in: .macOSAppleSilicon)
        XCTAssertEqual(resolved.requiredJavaMajorVersion, 8)
        XCTAssertEqual(resolved.legacyMinecraftArguments, "--username ${auth_player_name}")
        XCTAssertEqual(resolved.libraries.count, 1)
        XCTAssertTrue(resolved.libraries[0].isNative)
        XCTAssertEqual(resolved.libraries[0].extractExcludes, ["META-INF/"])
    }

    func testDetectsCycleAndMissingMainClass() {
        let first = MinecraftVersionMetadata(id: "a", inheritsFrom: "b", mainClass: "Main")
        let duplicate = MinecraftVersionMetadata(id: "a", inheritsFrom: "b", mainClass: "Main")
        XCTAssertThrowsError(try MinecraftVersionMerger.merge(chain: [first, duplicate])) { error in
            XCTAssertEqual(error as? MinecraftError, .cyclicInheritance(["a", "a"]))
        }

        let noMain = MinecraftVersionMetadata(id: "broken")
        XCTAssertThrowsError(try MinecraftVersionMerger.merge(chain: [noMain])) { error in
            XCTAssertEqual(error as? MinecraftError, .missingMainClass(versionID: "broken"))
        }
    }

    func testRejectsLibraryArtifactPathThatEscapesLibrariesDirectory() {
        let profile = MinecraftVersionMetadata(
            id: "malicious-loader",
            mainClass: "net.minecraft.client.main.Main",
            libraries: [
                MinecraftLibrary(
                    name: "com.example:payload:1.0",
                    downloads: LibraryDownloads(
                        artifact: DownloadArtifact(
                            path: "../../Library/LaunchAgents/payload.jar",
                            sha1: "abc",
                            size: 1,
                            url: URL(string: "https://example.com/payload.jar")!
                        )
                    )
                ),
            ]
        )

        XCTAssertThrowsError(try MinecraftVersionMerger.merge(chain: [profile])) { error in
            XCTAssertEqual(error as? MinecraftError, .unsafeArtifactPath("../../Library/LaunchAgents/payload.jar"))
        }
    }

    func testRejectsNativeClassifierPathThatEscapesLibrariesDirectory() {
        let profile = MinecraftVersionMetadata(
            id: "1.12.2",
            mainClass: "net.minecraft.client.main.Main",
            libraries: [
                MinecraftLibrary(
                    name: "org.lwjgl.lwjgl:lwjgl-platform:2.9.4",
                    downloads: LibraryDownloads(
                        classifiers: [
                            "natives-osx": DownloadArtifact(
                                path: "/tmp/natives.jar",
                                sha1: "osxsha",
                                size: 42,
                                url: URL(string: "https://libraries.minecraft.net/natives-osx.jar")!
                            ),
                        ]
                    ),
                    natives: ["osx": "natives-osx"]
                ),
            ]
        )

        XCTAssertThrowsError(try MinecraftVersionMerger.merge(chain: [profile], in: .macOSAppleSilicon)) { error in
            XCTAssertEqual(error as? MinecraftError, .unsafeArtifactPath("/tmp/natives.jar"))
        }
    }

    func testRejectsVersionIDThatIsNotASinglePathComponent() {
        let profile = MinecraftVersionMetadata(
            id: "../../escape",
            mainClass: "net.minecraft.client.main.Main"
        )

        XCTAssertThrowsError(try MinecraftVersionMerger.merge(chain: [profile])) { error in
            XCTAssertEqual(error as? MinecraftError, .unsafeArtifactPath("../../escape"))
        }
    }

    func testAssetObjectDecodingRejectsNonSHA1Hashes() throws {
        let validHash = "bdf48ef6b5d0d23bbb02e17d04865216179f510a"
        let valid = try JSONDecoder().decode(
            AssetObject.self,
            from: Data(#"{"hash":"\#(validHash)","size":5}"#.utf8)
        )
        XCTAssertEqual(valid.relativeObjectPath, "bd/\(validHash)")

        XCTAssertThrowsError(
            try JSONDecoder().decode(AssetObject.self, from: Data(#"{"hash":"../../../../evil","size":5}"#.utf8))
        )
        XCTAssertThrowsError(
            try JSONDecoder().decode(AssetObject.self, from: Data(#"{"hash":"abc","size":5}"#.utf8))
        )
    }
}
