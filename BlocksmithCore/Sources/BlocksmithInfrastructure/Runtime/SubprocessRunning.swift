import Foundation
import BlocksmithDomain

/// Standard output, standard error, and exit status captured from a short-lived subprocess.
public struct SubprocessOutput: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public init(exitCode: Int32, stdout: String, stderr: String) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

/// Abstracts synchronous-style helper subprocess execution (such as `java_home`, `java -version`, `lipo`, `zip`, `unzip`)
/// so runtime detection and archive operations stay deterministically testable offline.
public protocol SubprocessRunning: Sendable {
    func run(executableURL: URL, arguments: [String]) async throws -> SubprocessOutput
    func run(executableURL: URL, arguments: [String], workingDirectoryURL: URL?) async throws -> SubprocessOutput
}

public extension SubprocessRunning {
    func run(executableURL: URL, arguments: [String], workingDirectoryURL: URL?) async throws -> SubprocessOutput {
        try await run(executableURL: executableURL, arguments: arguments)
    }
}

/// `Foundation.Process`-backed implementation invoking binaries directly with argument arrays (never `/bin/sh`).
public struct FoundationSubprocessRunner: SubprocessRunning {
    public init() {}

    public func run(executableURL: URL, arguments: [String]) async throws -> SubprocessOutput {
        try await run(executableURL: executableURL, arguments: arguments, workingDirectoryURL: nil)
    }

    public func run(
        executableURL: URL,
        arguments: [String],
        workingDirectoryURL: URL?
    ) async throws -> SubprocessOutput {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = executableURL
                process.arguments = arguments
                if let workingDirectoryURL {
                    process.currentDirectoryURL = workingDirectoryURL
                }

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                do {
                    try process.run()
                } catch {
                    try? stdoutPipe.fileHandleForWriting.close()
                    try? stderrPipe.fileHandleForWriting.close()
                    continuation.resume(
                        throwing: JavaRuntimeError.probeFailed(
                            path: executableURL.path,
                            reason: error.localizedDescription
                        )
                    )
                    return
                }

                // Close parent write ends immediately so pipe reads observe EOF when the child exits.
                try? stdoutPipe.fileHandleForWriting.close()
                try? stderrPipe.fileHandleForWriting.close()

                let readerGroup = DispatchGroup()
                let stdoutBox = LockedDataBox()
                let stderrBox = LockedDataBox()

                readerGroup.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    let data = (try? stdoutPipe.fileHandleForReading.readToEnd()) ?? Data()
                    stdoutBox.set(data)
                    readerGroup.leave()
                }

                readerGroup.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    let data = (try? stderrPipe.fileHandleForReading.readToEnd()) ?? Data()
                    stderrBox.set(data)
                    readerGroup.leave()
                }

                process.waitUntilExit()
                readerGroup.wait()

                let output = SubprocessOutput(
                    exitCode: process.terminationStatus,
                    stdout: String(decoding: stdoutBox.get(), as: UTF8.self),
                    stderr: String(decoding: stderrBox.get(), as: UTF8.self)
                )
                continuation.resume(returning: output)
            }
        }
    }
}

private final class LockedDataBox: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func set(_ newData: Data) {
        lock.withLock { data = newData }
    }

    func get() -> Data {
        lock.withLock { data }
    }
}
