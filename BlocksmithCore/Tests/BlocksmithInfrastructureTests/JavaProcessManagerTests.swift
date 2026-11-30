import XCTest
@testable import BlocksmithInfrastructure
@testable import BlocksmithDomain

final class JavaProcessManagerTests: XCTestCase {
    private var tempRootURL: URL!

    override func setUp() {
        super.setUp()
        tempRootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("BlocksmithProcessTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempRootURL, withIntermediateDirectories: true)
    }

    override func tearDown() {
        if let tempRootURL {
            try? FileManager.default.removeItem(at: tempRootURL)
        }
        super.tearDown()
    }

    func testCapturesStdoutStderrRotatesLogsAndRedactsAccessToken() async throws {
        let workDir = tempRootURL.appendingPathComponent("game", isDirectory: true)
        let logsDir = tempRootURL.appendingPathComponent("logs", isDirectory: true)
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: logsDir, withIntermediateDirectories: true)

        // Pre-seed 3 older logs; retainedLogFiles = 2 should prune down to 1 before writing the 2nd.
        for index in 1...3 {
            let oldLog = logsDir.appendingPathComponent("launch-2025010\(index)-000000-000.log")
            try Data("old log \(index)\n".utf8).write(to: oldLog)
        }

        let scriptURL = try makeExecutableScript(
            name: "echo_test.py",
            body: """
            #!/usr/bin/env python3
            import sys
            print("hello stdout 1", flush=True)
            print("warn stderr 1", file=sys.stderr, flush=True)
            print("hello stdout 2", flush=True)
            """
        )

        let instanceID = UUID()
        let command = makeLaunchCommand(
            instanceID: instanceID,
            executableURL: scriptURL,
            arguments: ["-Xmx2G", "--accessToken", "super-secret-token-value"],
            workingDirectoryURL: workDir
        )

        let manager = JavaProcessManager(logger: SilentLogger())
        let stream = try await manager.start(command: command, logDirectoryURL: logsDir, retainedLogFiles: 2)

        var startedPID: Int32?
        var stdoutLines: [String] = []
        var stderrLines: [String] = []
        var exitedCode: Int32?
        var detectedCrashURL: URL?

        for await event in stream {
            switch event {
            case .started(_, let pid, _):
                startedPID = pid
            case .output(_, .stdout, let line, _):
                stdoutLines.append(line)
            case .output(_, .stderr, let line, _):
                stderrLines.append(line)
            case .output(_, .system, _, _):
                break
            case .exited(_, let code, let crashReportURL, _):
                exitedCode = code
                detectedCrashURL = crashReportURL
            }
        }

        XCTAssertNotNil(startedPID)
        XCTAssertEqual(stdoutLines, ["hello stdout 1", "hello stdout 2"])
        XCTAssertEqual(stderrLines, ["warn stderr 1"])
        XCTAssertEqual(exitedCode, 0)
        XCTAssertNil(detectedCrashURL)

        let stillRunning = await manager.isRunning(instanceID: instanceID)
        XCTAssertFalse(stillRunning)

        let logFiles = try FileManager.default.contentsOfDirectory(
            at: logsDir,
            includingPropertiesForKeys: nil
        )
        .filter { $0.pathExtension == "log" }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }

        XCTAssertEqual(logFiles.count, 2)
        let latestLogContents = try String(contentsOf: XCTUnwrap(logFiles.last), encoding: .utf8)
        XCTAssertTrue(latestLogContents.contains("hello stdout 1"))
        XCTAssertTrue(latestLogContents.contains("warn stderr 1"))
        XCTAssertTrue(latestLogContents.contains("[REDACTED]"))
        XCTAssertFalse(latestLogContents.contains("super-secret-token-value"))
    }

    func testRejectsConcurrentLaunchAndSupportsGracefulTermination() async throws {
        let workDir = tempRootURL.appendingPathComponent("sleep_game", isDirectory: true)
        let logsDir = tempRootURL.appendingPathComponent("sleep_logs", isDirectory: true)
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)

        let scriptURL = try makeExecutableScript(
            name: "sleep_test.py",
            body: """
            #!/usr/bin/env python3
            import signal, sys, time
            def handle_term(signum, frame):
                print("received sigterm", flush=True)
                sys.exit(0)
            signal.signal(signal.SIGTERM, handle_term)
            print("ready", flush=True)
            while True:
                time.sleep(0.05)
            """
        )

        let instanceID = UUID()
        let command = makeLaunchCommand(
            instanceID: instanceID,
            executableURL: scriptURL,
            arguments: [],
            workingDirectoryURL: workDir
        )

        let manager = JavaProcessManager(logger: SilentLogger())
        let stream = try await manager.start(command: command, logDirectoryURL: logsDir, retainedLogFiles: 5)

        let isRunningInitially = await manager.isRunning(instanceID: instanceID)
        XCTAssertTrue(isRunningInitially)

        do {
            _ = try await manager.start(command: command, logDirectoryURL: logsDir, retainedLogFiles: 5)
            XCTFail("Expected instanceAlreadyRunning")
        } catch let error as LaunchError {
            XCTAssertEqual(error, .instanceAlreadyRunning(instanceID))
        }

        var sawExit = false
        for await event in stream {
            switch event {
            case .output(_, .stdout, let line, _) where line == "ready":
                try await manager.terminate(instanceID: instanceID, force: false)
            case .exited:
                sawExit = true
            default:
                break
            }
        }

        XCTAssertTrue(sawExit)
        let isRunningAfter = await manager.isRunning(instanceID: instanceID)
        XCTAssertFalse(isRunningAfter)
    }

    func testDetectsNewlyWrittenCrashReportOnNonZeroExit() async throws {
        let workDir = tempRootURL.appendingPathComponent("crash_game", isDirectory: true)
        let crashDir = workDir.appendingPathComponent("crash-reports", isDirectory: true)
        let logsDir = tempRootURL.appendingPathComponent("crash_logs", isDirectory: true)
        try FileManager.default.createDirectory(at: crashDir, withIntermediateDirectories: true)

        let staleCrash = crashDir.appendingPathComponent("crash-old.txt")
        try Data("stale".utf8).write(to: staleCrash)

        let scriptURL = try makeExecutableScript(
            name: "crash_test.py",
            body: """
            #!/usr/bin/env python3
            import os, sys
            crash_path = os.path.join(os.getcwd(), "crash-reports", "crash-2026-11-30-client.txt")
            with open(crash_path, "w") as f:
                f.write("Minecraft Crash Report\\n")
            print("Fatal crash!", file=sys.stderr, flush=True)
            sys.exit(2)
            """
        )

        let command = makeLaunchCommand(
            instanceID: UUID(),
            executableURL: scriptURL,
            arguments: [],
            workingDirectoryURL: workDir
        )

        let manager = JavaProcessManager(logger: SilentLogger())
        let stream = try await manager.start(command: command, logDirectoryURL: logsDir, retainedLogFiles: 5)

        var exitStatus: Int32?
        var crashURL: URL?
        for await event in stream {
            if case .exited(_, let code, let detectedURL, _) = event {
                exitStatus = code
                crashURL = detectedURL
            }
        }

        XCTAssertEqual(exitStatus, 2)
        XCTAssertEqual(crashURL?.lastPathComponent, "crash-2026-11-30-client.txt")
    }

    // MARK: - Helpers

    private func makeExecutableScript(name: String, body: String) throws -> URL {
        let url = tempRootURL.appendingPathComponent(name, isDirectory: false)
        try Data(body.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    private func makeLaunchCommand(
        instanceID: UUID,
        executableURL: URL,
        arguments: [String],
        workingDirectoryURL: URL
    ) -> LaunchCommand {
        let runtime = JavaRuntime(
            executableURL: executableURL,
            homeURL: executableURL.deletingLastPathComponent(),
            versionString: "21.0.5",
            majorVersion: 21,
            vendor: "Test",
            architecture: .arm64
        )
        return LaunchCommand(
            instanceID: instanceID,
            executableURL: executableURL,
            arguments: arguments,
            workingDirectoryURL: workingDirectoryURL,
            nativesDirectoryURL: tempRootURL.appendingPathComponent("natives", isDirectory: true),
            javaRuntime: runtime,
            resolvedVersionID: "1.21.4"
        )
    }
}
