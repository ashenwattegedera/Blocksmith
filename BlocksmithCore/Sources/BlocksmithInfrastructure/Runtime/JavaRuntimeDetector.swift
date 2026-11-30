import Foundation
import BlocksmithDomain

/// Discovers system JDKs on macOS using `/usr/libexec/java_home -V`, probes binaries,
/// inspects Mach-O architecture, and selects compatible runtimes per Mojang metadata.
public final class JavaRuntimeDetector: JavaRuntimeResolving, Sendable {
    private let subprocessRunner: SubprocessRunning
    private let javaHomeExecutableURL: URL
    private let lipoExecutableURL: URL
    private let fileExistsCheck: @Sendable (String) -> Bool
    private let isExecutableCheck: @Sendable (String) -> Bool
    private let logger: AppLogging

    public init(
        subprocessRunner: SubprocessRunning = FoundationSubprocessRunner(),
        javaHomeExecutableURL: URL = URL(fileURLWithPath: "/usr/libexec/java_home"),
        lipoExecutableURL: URL = URL(fileURLWithPath: "/usr/bin/lipo"),
        fileExistsCheck: @escaping @Sendable (String) -> Bool = { FileManager.default.fileExists(atPath: $0) },
        isExecutableCheck: @escaping @Sendable (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) },
        logger: AppLogging
    ) {
        self.subprocessRunner = subprocessRunner
        self.javaHomeExecutableURL = javaHomeExecutableURL
        self.lipoExecutableURL = lipoExecutableURL
        self.fileExistsCheck = fileExistsCheck
        self.isExecutableCheck = isExecutableCheck
        self.logger = logger
    }

    public func discoverRuntimes() async throws -> [JavaRuntime] {
        guard fileExistsCheck(javaHomeExecutableURL.path) else {
            logger.warning("macOS java_home utility not found at \(javaHomeExecutableURL.path)", category: .runtime)
            return []
        }

        let homeOutput = try await subprocessRunner.run(
            executableURL: javaHomeExecutableURL,
            arguments: ["-V"]
        )

        // `/usr/libexec/java_home -V` prints its table on stderr (and exits non-zero if none installed).
        let combinedOutput = [homeOutput.stderr, homeOutput.stdout]
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        let entries = JavaVersionParser.parseJavaHomeOutput(combinedOutput)

        var seenPaths = Set<String>()
        var runtimes: [JavaRuntime] = []

        for entry in entries {
            let executableURL = entry.homeURL
                .appendingPathComponent("bin", isDirectory: true)
                .appendingPathComponent("java", isDirectory: false)
                .standardizedFileURL
            guard seenPaths.insert(executableURL.path).inserted else { continue }

            do {
                let probed = try await inspectRuntime(
                    at: executableURL,
                    fallbackVendor: entry.vendor,
                    fallbackArchitecture: entry.architecture,
                    isManualOverride: false
                )
                runtimes.append(probed)
            } catch {
                logger.warning(
                    "Skipping registered Java runtime at \(executableURL.path): \(error.localizedDescription)",
                    category: .runtime
                )
            }
        }

        let sorted = JavaRuntimeSelector.sortForDisplay(runtimes)
        logger.info("Discovered \(sorted.count) system Java runtime(s)", category: .runtime)
        return sorted
    }

    public func inspectRuntime(at executableURL: URL) async throws -> JavaRuntime {
        try await inspectRuntime(
            at: executableURL,
            fallbackVendor: nil,
            fallbackArchitecture: nil,
            isManualOverride: false
        )
    }

    public func resolveRuntime(
        requiredMajorVersion: Int,
        overridePath: URL?
    ) async throws -> JavaRuntime {
        if let overridePath {
            let inspected = try await inspectRuntime(
                at: overridePath,
                fallbackVendor: nil,
                fallbackArchitecture: nil,
                isManualOverride: true
            )
            return try JavaRuntimeSelector.select(
                requiredMajorVersion: requiredMajorVersion,
                discovered: [],
                overrideRuntime: inspected
            )
        }

        let discovered = try await discoverRuntimes()
        return try JavaRuntimeSelector.select(
            requiredMajorVersion: requiredMajorVersion,
            discovered: discovered,
            overrideRuntime: nil
        )
    }

    private func inspectRuntime(
        at executableURL: URL,
        fallbackVendor: String?,
        fallbackArchitecture: JavaArchitecture?,
        isManualOverride: Bool
    ) async throws -> JavaRuntime {
        let standardizedURL = executableURL.standardizedFileURL
        guard fileExistsCheck(standardizedURL.path) else {
            throw JavaRuntimeError.executableNotFound(path: standardizedURL.path)
        }
        guard isExecutableCheck(standardizedURL.path) else {
            throw JavaRuntimeError.notExecutable(path: standardizedURL.path)
        }

        let versionOutput = try await subprocessRunner.run(
            executableURL: standardizedURL,
            arguments: ["-version"]
        )
        let combinedVersion = [versionOutput.stderr, versionOutput.stdout]
            .filter { !$0.isEmpty }
            .joined(separator: "\n")

        guard versionOutput.exitCode == 0,
              let parsedVersion = JavaVersionParser.parseJavaVersionOutput(combinedVersion) else {
            let reason = combinedVersion.trimmingCharacters(in: .whitespacesAndNewlines)
            throw JavaRuntimeError.probeFailed(
                path: standardizedURL.path,
                reason: reason.isEmpty ? "Unrecognized `java -version` output (exit \(versionOutput.exitCode))" : reason
            )
        }

        let detectedArch = await detectBinaryArchitecture(
            at: standardizedURL,
            fallback: fallbackArchitecture ?? parsedVersion.architectureHint ?? .unknown
        )

        let inferredHome = inferHomeDirectory(from: standardizedURL)
        let vendor = (parsedVersion.vendor == "OpenJDK" ? fallbackVendor : nil) ?? parsedVersion.vendor

        return JavaRuntime(
            executableURL: standardizedURL,
            homeURL: inferredHome,
            versionString: parsedVersion.versionString,
            majorVersion: parsedVersion.majorVersion,
            vendor: vendor,
            architecture: detectedArch,
            isManualOverride: isManualOverride
        )
    }

    private func detectBinaryArchitecture(
        at executableURL: URL,
        fallback: JavaArchitecture
    ) async -> JavaArchitecture {
        guard fileExistsCheck(lipoExecutableURL.path) else {
            return fallback
        }

        guard let output = try? await subprocessRunner.run(
            executableURL: lipoExecutableURL,
            arguments: ["-archs", executableURL.path]
        ), output.exitCode == 0 else {
            return fallback
        }

        let parsed = JavaVersionParser.parseLipoArchsOutput(output.stdout + "\n" + output.stderr)
        return parsed == .unknown ? fallback : parsed
    }

    private func inferHomeDirectory(from executableURL: URL) -> URL {
        let parent = executableURL.deletingLastPathComponent()
        if parent.lastPathComponent == "bin" {
            return parent.deletingLastPathComponent()
        }
        return parent
    }
}
