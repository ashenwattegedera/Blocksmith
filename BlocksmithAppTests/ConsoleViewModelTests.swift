import XCTest
@testable import Blocksmith
import BlocksmithDomain
import BlocksmithApplication

@MainActor
final class ConsoleViewModelTests: XCTestCase {
    func testFilterSearchExportAndClear() {
        let fixedDate = Date(timeIntervalSince1970: 1_796_034_600)
        let debugEntry = ConsoleLogEntry(timestamp: fixedDate, level: .debug, source: "JVM", message: "Classloading started")
        let infoEntry = ConsoleLogEntry(timestamp: fixedDate, level: .info, source: "Minecraft", message: "Sound engine initialized")
        let errorEntry = ConsoleLogEntry(timestamp: fixedDate, level: .error, source: "Main", message: "Missing texture atlas")

        let viewModel = ConsoleViewModel(entries: [debugEntry, infoEntry])
        viewModel.append(errorEntry)

        XCTAssertEqual(viewModel.filteredEntries.count, 3)

        viewModel.minimumLevel = .warning
        XCTAssertEqual(viewModel.filteredEntries.map(\.source), ["Main"])

        viewModel.minimumLevel = .debug
        viewModel.searchText = "sound"
        XCTAssertEqual(viewModel.filteredEntries.map(\.source), ["Minecraft"])
        XCTAssertTrue(viewModel.formattedExportText.contains("[INFO] [Minecraft] Sound engine initialized"))

        viewModel.clear()
        XCTAssertTrue(viewModel.entries.isEmpty)
        XCTAssertTrue(viewModel.formattedExportText.isEmpty)
    }

    func testAttachStreamsLiveProcessEventsAndTracksCrashReportAndStop() async {
        let instance = MinecraftInstance(name: "Live Game", gameVersion: "1.21.4")
        let crashURL = URL(fileURLWithPath: "/tmp/crash-reports/crash-1.txt")
        let mockCoordinator = MockConsoleLaunchCoordinator()
        let viewModel = ConsoleViewModel(launchCoordinator: mockCoordinator)

        var didInvokeExitCallback = false
        let stream = AsyncStream<ProcessEvent> { continuation in
            let now = Date()
            continuation.yield(.started(instanceID: instance.id, processIdentifier: 9001, timestamp: now))
            continuation.yield(.output(instanceID: instance.id, stream: .stdout, line: "[Render thread/INFO]: Loaded", timestamp: now))
            continuation.yield(.output(instanceID: instance.id, stream: .stderr, line: "[main/WARN]: Missing optional lib", timestamp: now))
            continuation.yield(.output(instanceID: instance.id, stream: .stderr, line: "[main/ERROR]: Fatal NullPointerException", timestamp: now))
            continuation.yield(.exited(instanceID: instance.id, exitCode: 1, crashReportURL: crashURL, timestamp: now))
            continuation.finish()
        }

        viewModel.attach(to: stream, instance: instance) {
            didInvokeExitCallback = true
        }

        await waitUntil { !viewModel.isProcessRunning && didInvokeExitCallback }

        XCTAssertEqual(viewModel.activeInstanceName, "Live Game")
        XCTAssertEqual(viewModel.lastExitCode, 1)
        XCTAssertEqual(viewModel.crashReportURL, crashURL)
        XCTAssertEqual(viewModel.entries.count, 5)
        XCTAssertEqual(viewModel.entries[1].level, .info)
        XCTAssertEqual(viewModel.entries[2].level, .warning)
        XCTAssertEqual(viewModel.entries[3].level, .error)
        XCTAssertEqual(viewModel.entries[4].level, .error)

        await viewModel.stopActiveProcess(force: true)
        let stoppedID = await mockCoordinator.stoppedInstanceID
        let forced = await mockCoordinator.stoppedForceFlag
        XCTAssertEqual(stoppedID, instance.id)
        XCTAssertEqual(forced, true)
    }

    private func waitUntil(condition: @MainActor () -> Bool) async {
        for _ in 0..<200 {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }
}

private actor MockConsoleLaunchCoordinator: LaunchCoordinating {
    private(set) var stoppedInstanceID: UUID?
    private(set) var stoppedForceFlag: Bool?

    func launch(instanceID: UUID, player: LaunchPlayerProfile?) async throws -> AsyncStream<ProcessEvent> {
        AsyncStream { $0.finish() }
    }

    func stop(instanceID: UUID, force: Bool) async throws {
        stoppedInstanceID = instanceID
        stoppedForceFlag = force
    }

    func isRunning(instanceID: UUID) async -> Bool { false }
    func runningInstances() async -> [RunningProcessInfo] { [] }
    func discoverJavaRuntimes() async throws -> [JavaRuntime] { [] }
    func inspectJavaRuntime(at executableURL: URL) async throws -> JavaRuntime {
        throw JavaRuntimeError.executableNotFound(path: executableURL.path)
    }
}
