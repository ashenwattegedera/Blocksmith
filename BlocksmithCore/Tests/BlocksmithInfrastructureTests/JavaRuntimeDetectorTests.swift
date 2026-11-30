import XCTest
@testable import BlocksmithInfrastructure
@testable import BlocksmithDomain

final class JavaRuntimeDetectorTests: XCTestCase {
    func testDiscoverRuntimesProbesAllEntriesAndOrdersAppleSiliconFirst() async throws {
        let arm21Path = "/Library/Java/temurin-21.jdk/Contents/Home/bin/java"
        let x6417Path = "/Library/Java/zulu-17.jdk/Contents/Home/bin/java"

        let runner = MockSubprocessRunner { executableURL, arguments in
            switch executableURL.path {
            case "/usr/libexec/java_home":
                XCTAssertEqual(arguments, ["-V"])
                return SubprocessOutput(
                    exitCode: 0,
                    stdout: "",
                    stderr: """
                    Matching Java Virtual Machines (2):
                        17.0.12 (x86_64) "Azul Systems, Inc." - "Zulu 17" /Library/Java/zulu-17.jdk/Contents/Home
                        21.0.5 (arm64) "Eclipse Adoptium" - "Temurin 21" /Library/Java/temurin-21.jdk/Contents/Home
                    """
                )
            case arm21Path:
                return SubprocessOutput(
                    exitCode: 0,
                    stdout: "",
                    stderr: "openjdk version \"21.0.5\" 2024-10-15 LTS\nOpenJDK Runtime Environment Temurin-21.0.5"
                )
            case x6417Path:
                return SubprocessOutput(
                    exitCode: 0,
                    stdout: "",
                    stderr: "openjdk version \"17.0.12\" 2024-07-16\nOpenJDK Runtime Environment Zulu17.52"
                )
            case "/usr/bin/lipo":
                if arguments == ["-archs", arm21Path] {
                    return SubprocessOutput(exitCode: 0, stdout: "arm64\n", stderr: "")
                }
                if arguments == ["-archs", x6417Path] {
                    return SubprocessOutput(exitCode: 0, stdout: "x86_64\n", stderr: "")
                }
                return SubprocessOutput(exitCode: 1, stdout: "", stderr: "")
            default:
                XCTFail("Unexpected executable probed: \(executableURL.path)")
                return SubprocessOutput(exitCode: 1, stdout: "", stderr: "")
            }
        }

        let detector = JavaRuntimeDetector(
            subprocessRunner: runner,
            fileExistsCheck: { path in
                [
                    "/usr/libexec/java_home",
                    "/usr/bin/lipo",
                    arm21Path,
                    x6417Path,
                ].contains(path)
            },
            isExecutableCheck: { path in
                [arm21Path, x6417Path].contains(path)
            },
            logger: SilentLogger()
        )

        let discovered = try await detector.discoverRuntimes()
        XCTAssertEqual(discovered.count, 2)
        XCTAssertEqual(discovered[0].executableURL.path, arm21Path)
        XCTAssertEqual(discovered[0].majorVersion, 21)
        XCTAssertEqual(discovered[0].architecture, .arm64)
        XCTAssertEqual(discovered[0].vendor, "Eclipse Adoptium")

        XCTAssertEqual(discovered[1].executableURL.path, x6417Path)
        XCTAssertEqual(discovered[1].majorVersion, 17)
        XCTAssertEqual(discovered[1].architecture, .x86_64)
        XCTAssertEqual(discovered[1].vendor, "Azul Zulu")

        let resolved17 = try await detector.resolveRuntime(requiredMajorVersion: 17, overridePath: nil)
        XCTAssertEqual(resolved17.executableURL.path, x6417Path)
    }

    func testResolveRuntimeValidatesOverrideMissingNonExecutableAndIncompatible() async throws {
        let validJava17 = "/custom/jdk17/bin/java"
        let nonExecutableJava = "/custom/chmod000/bin/java"
        let missingJava = "/custom/missing/bin/java"

        let runner = MockSubprocessRunner { executableURL, _ in
            switch executableURL.path {
            case validJava17:
                return SubprocessOutput(
                    exitCode: 0,
                    stdout: "",
                    stderr: "openjdk version \"17.0.12\"\nOpenJDK Runtime Environment Temurin-17.0.12"
                )
            case "/usr/bin/lipo":
                return SubprocessOutput(exitCode: 0, stdout: "arm64\n", stderr: "")
            default:
                return SubprocessOutput(exitCode: 1, stdout: "", stderr: "")
            }
        }

        let detector = JavaRuntimeDetector(
            subprocessRunner: runner,
            fileExistsCheck: { path in
                [validJava17, nonExecutableJava, "/usr/bin/lipo"].contains(path)
            },
            isExecutableCheck: { path in
                path == validJava17
            },
            logger: SilentLogger()
        )

        // Compatible manual override succeeds with isManualOverride = true
        let resolved = try await detector.resolveRuntime(
            requiredMajorVersion: 17,
            overridePath: URL(fileURLWithPath: validJava17)
        )
        XCTAssertTrue(resolved.isManualOverride)
        XCTAssertEqual(resolved.majorVersion, 17)

        // Missing file throws .executableNotFound
        do {
            _ = try await detector.resolveRuntime(
                requiredMajorVersion: 17,
                overridePath: URL(fileURLWithPath: missingJava)
            )
            XCTFail("Expected executableNotFound")
        } catch let error as JavaRuntimeError {
            XCTAssertEqual(error, .executableNotFound(path: missingJava))
        }

        // Non-executable file throws .notExecutable
        do {
            _ = try await detector.resolveRuntime(
                requiredMajorVersion: 17,
                overridePath: URL(fileURLWithPath: nonExecutableJava)
            )
            XCTFail("Expected notExecutable")
        } catch let error as JavaRuntimeError {
            XCTAssertEqual(error, .notExecutable(path: nonExecutableJava))
        }

        // Incompatible Java version throws .incompatibleVersion
        do {
            _ = try await detector.resolveRuntime(
                requiredMajorVersion: 21,
                overridePath: URL(fileURLWithPath: validJava17)
            )
            XCTFail("Expected incompatibleVersion")
        } catch let error as JavaRuntimeError {
            XCTAssertEqual(
                error,
                .incompatibleVersion(path: validJava17, foundMajor: 17, requiredMajor: 21)
            )
        }
    }
}

private struct MockSubprocessRunner: SubprocessRunning {
    let handler: @Sendable (URL, [String]) throws -> SubprocessOutput

    func run(executableURL: URL, arguments: [String]) async throws -> SubprocessOutput {
        try handler(executableURL, arguments)
    }
}
