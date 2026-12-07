import Darwin
import Foundation
import BlocksmithDomain

/// Starts and monitors `Foundation.Process` child instances using direct argument arrays,
/// streaming `stdout`/`stderr`, writing rotating logs, and detecting crash reports on non-zero exit.
public final class JavaProcessManager: JavaProcessManaging, Sendable {
    /// Maximum number of undelivered events kept per process for a slow or absent consumer.
    ///
    /// When exceeded, the oldest events are dropped from the live stream only; the log file on
    /// disk always receives every line.
    public static let defaultEventBufferLimit = 10_000

    private let registry: ProcessRegistry
    private let logger: AppLogging
    private let eventBufferLimit: Int

    public init(
        registry: ProcessRegistry = ProcessRegistry(),
        logger: AppLogging,
        eventBufferLimit: Int = JavaProcessManager.defaultEventBufferLimit
    ) {
        self.registry = registry
        self.logger = logger
        self.eventBufferLimit = max(1, eventBufferLimit)
    }

    public func isRunning(instanceID: UUID) async -> Bool {
        await registry.isRunning(instanceID: instanceID)
    }

    public func runningInstances() async -> [RunningProcessInfo] {
        await registry.runningInstances()
    }

    public func terminate(instanceID: UUID, force: Bool) async throws {
        try await registry.terminate(instanceID: instanceID, force: force)
    }

    public func start(
        command: LaunchCommand,
        logDirectoryURL: URL,
        retainedLogFiles: Int
    ) async throws -> AsyncStream<ProcessEvent> {
        if await registry.isRunning(instanceID: command.instanceID) {
            throw LaunchError.instanceAlreadyRunning(command.instanceID)
        }

        let crashReportsDir = command.workingDirectoryURL.appendingPathComponent("crash-reports", isDirectory: true)
        let preExistingCrashReports = Self.listCrashReportNames(in: crashReportsDir)

        let logWriter: RotatingLogWriter
        do {
            logWriter = try RotatingLogWriter(
                logDirectoryURL: logDirectoryURL,
                retainedLogFiles: retainedLogFiles,
                instanceName: command.resolvedVersionID,
                versionID: command.resolvedVersionID
            )
        } catch {
            throw LaunchError.processLaunchFailed(reason: "Unable to create log file: \(error.localizedDescription)")
        }

        let redactedCommandLine = ([command.executableURL.path] + command.redactedArguments).joined(separator: " ")
        await logWriter.writeHeaderLine("Command: \(redactedCommandLine)")

        let process = Process()
        process.executableURL = command.executableURL
        process.arguments = command.arguments
        process.currentDirectoryURL = command.workingDirectoryURL

        if !command.environment.isEmpty {
            var mergedEnvironment = ProcessInfo.processInfo.environment
            for (key, value) in command.environment {
                mergedEnvironment[key] = value
            }
            process.environment = mergedEnvironment
        }

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let (lineStream, lineContinuation) = AsyncStream<(ProcessOutputStream, String, Date)>.makeStream()
        let stdoutReader = PipeLineReader(stream: .stdout) { line, timestamp in
            lineContinuation.yield((.stdout, line, timestamp))
        }
        let stderrReader = PipeLineReader(stream: .stderr) { line, timestamp in
            lineContinuation.yield((.stderr, line, timestamp))
        }

        let terminationState = ProcessTerminationState()
        process.terminationHandler = { terminatedProcess in
            terminationState.markExited(status: terminatedProcess.terminationStatus)
        }

        stdoutReader.attach(to: stdoutPipe.fileHandleForReading)
        stderrReader.attach(to: stderrPipe.fileHandleForReading)

        do {
            try process.run()
        } catch {
            stdoutReader.detach(handle: stdoutPipe.fileHandleForReading)
            stderrReader.detach(handle: stderrPipe.fileHandleForReading)
            try? stdoutPipe.fileHandleForWriting.close()
            try? stderrPipe.fileHandleForWriting.close()
            lineContinuation.finish()
            await logWriter.close()
            throw LaunchError.processLaunchFailed(reason: error.localizedDescription)
        }

        // Close parent write ends immediately so readers observe EOF cleanly when the child terminates.
        try? stdoutPipe.fileHandleForWriting.close()
        try? stderrPipe.fileHandleForWriting.close()

        let pid = process.processIdentifier
        let startDate = Date()
        let processBox = UncheckedProcessBox(process: process)

        let info = RunningProcessInfo(
            instanceID: command.instanceID,
            processIdentifier: pid,
            startedAt: startDate,
            executablePath: command.executableURL.path
        )

        do {
            try await registry.register(instanceID: command.instanceID, info: info) { force in
                if force {
                    _ = Darwin.kill(pid, SIGKILL)
                } else {
                    processBox.terminate()
                }
            }
        } catch {
            processBox.terminate()
            lineContinuation.finish()
            await logWriter.close()
            throw error
        }

        logger.info(
            "Started instance \(command.instanceID.uuidString) with pid \(pid)",
            category: .launch
        )

        return AsyncStream<ProcessEvent>(bufferingPolicy: .bufferingNewest(eventBufferLimit)) { eventContinuation in
            eventContinuation.yield(
                .started(instanceID: command.instanceID, processIdentifier: pid, timestamp: startDate)
            )

            // The driver supervises the process for its whole lifetime: it keeps writing the log
            // file and unregisters the instance even after the event consumer goes away (for
            // example when the console switches to another instance). It is intentionally not
            // cancelled on consumer termination; yields to a terminated continuation are no-ops.
            Task {
                // Wait for both output pipes to drain, then close the internal line stream so all lines flush first.
                let eofTask = Task {
                    await stdoutReader.waitForEOF()
                    await stderrReader.waitForEOF()
                    lineContinuation.finish()
                }

                for await (stream, line, timestamp) in lineStream {
                    await logWriter.write(stream: stream, line: line, timestamp: timestamp)
                    eventContinuation.yield(
                        .output(instanceID: command.instanceID, stream: stream, line: line, timestamp: timestamp)
                    )
                }

                await eofTask.value
                let exitCode = await terminationState.waitForExit()
                let exitTimestamp = Date()

                var detectedCrashReport: URL?
                if exitCode != 0 {
                    detectedCrashReport = Self.findNewestCrashReport(
                        in: crashReportsDir,
                        excluding: preExistingCrashReports
                    )
                    if let detectedCrashReport {
                        await logWriter.write(
                            stream: .system,
                            line: "Detected crash report: \(detectedCrashReport.path)",
                            timestamp: exitTimestamp
                        )
                    }
                }

                await logWriter.write(
                    stream: .system,
                    line: "Process exited with status code \(exitCode)",
                    timestamp: exitTimestamp
                )
                await logWriter.close()
                await registry.unregister(instanceID: command.instanceID)

                logger.info(
                    "Instance \(command.instanceID.uuidString) exited with code \(exitCode)",
                    category: .launch
                )

                eventContinuation.yield(
                    .exited(
                        instanceID: command.instanceID,
                        exitCode: exitCode,
                        crashReportURL: detectedCrashReport,
                        timestamp: exitTimestamp
                    )
                )
                eventContinuation.finish()
            }
        }
    }

    private static func listCrashReportNames(in directory: URL) -> Set<String> {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: directory.path),
              let items = try? fileManager.contentsOfDirectory(atPath: directory.path) else {
            return []
        }
        return Set(items)
    }

    private static func findNewestCrashReport(
        in directory: URL,
        excluding preExistingNames: Set<String>
    ) -> URL? {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: directory.path),
              let items = try? fileManager.contentsOfDirectory(
                  at: directory,
                  includingPropertiesForKeys: [.contentModificationDateKey],
                  options: [.skipsHiddenFiles]
              ) else {
            return nil
        }

        let newReports = items.filter { !preExistingNames.contains($0.lastPathComponent) }
        return newReports.max { lhs, rhs in
            let lhsDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let rhsDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return lhsDate < rhsDate
        }
    }
}

private final class UncheckedProcessBox: @unchecked Sendable {
    private let process: Process

    init(process: Process) {
        self.process = process
    }

    func terminate() {
        if process.isRunning {
            process.terminate()
        }
    }
}

private final class ProcessTerminationState: @unchecked Sendable {
    private let lock = NSLock()
    private var exitStatus: Int32?
    private var waiters: [CheckedContinuation<Int32, Never>] = []

    func markExited(status: Int32) {
        let continuations: [CheckedContinuation<Int32, Never>] = lock.withLock {
            guard exitStatus == nil else { return [] }
            exitStatus = status
            let pending = waiters
            waiters.removeAll()
            return pending
        }
        for continuation in continuations {
            continuation.resume(returning: status)
        }
    }

    func waitForExit() async -> Int32 {
        await withCheckedContinuation { continuation in
            let resolvedStatus: Int32? = lock.withLock {
                if let exitStatus {
                    return exitStatus
                }
                waiters.append(continuation)
                return nil
            }
            if let resolvedStatus {
                continuation.resume(returning: resolvedStatus)
            }
        }
    }
}

private final class PipeLineReader: @unchecked Sendable {
    private let stream: ProcessOutputStream
    private let onLine: @Sendable (String, Date) -> Void
    private let lock = NSLock()
    private var buffer = Data()
    private var isEOF = false
    private var eofWaiters: [CheckedContinuation<Void, Never>] = []

    init(
        stream: ProcessOutputStream,
        onLine: @escaping @Sendable (String, Date) -> Void
    ) {
        self.stream = stream
        self.onLine = onLine
    }

    func attach(to handle: FileHandle) {
        handle.readabilityHandler = { [weak self] readableHandle in
            guard let self else { return }
            let chunk = readableHandle.availableData
            if chunk.isEmpty {
                readableHandle.readabilityHandler = nil
                self.handleEOF()
            } else {
                self.consumeChunk(chunk)
            }
        }
    }

    func detach(handle: FileHandle) {
        handle.readabilityHandler = nil
        handleEOF()
    }

    func waitForEOF() async {
        await withCheckedContinuation { continuation in
            let alreadyDone: Bool = lock.withLock {
                if isEOF { return true }
                eofWaiters.append(continuation)
                return false
            }
            if alreadyDone {
                continuation.resume()
            }
        }
    }

    private func consumeChunk(_ chunk: Data) {
        let extractedLines: [String] = lock.withLock {
            buffer.append(chunk)
            var lines: [String] = []
            while let newlineIndex = buffer.firstIndex(of: 0x0A) {
                var lineData = buffer[..<newlineIndex]
                if lineData.last == 0x0D {
                    lineData = lineData.dropLast()
                }
                lines.append(String(decoding: lineData, as: UTF8.self))
                buffer.removeSubrange(...newlineIndex)
            }
            return lines
        }

        let now = Date()
        for line in extractedLines {
            onLine(line, now)
        }
    }

    private func handleEOF() {
        let (trailingLine, waiters): (String?, [CheckedContinuation<Void, Never>]) = lock.withLock {
            if isEOF {
                return (nil, [])
            }
            isEOF = true
            var remainder: String?
            if !buffer.isEmpty {
                var lineData = buffer[...]
                if lineData.last == 0x0D {
                    lineData = lineData.dropLast()
                }
                remainder = String(decoding: lineData, as: UTF8.self)
                buffer.removeAll()
            }
            let pending = eofWaiters
            eofWaiters.removeAll()
            return (remainder, pending)
        }

        if let trailingLine, !trailingLine.isEmpty {
            onLine(trailingLine, Date())
        }
        for waiter in waiters {
            waiter.resume()
        }
    }
}
