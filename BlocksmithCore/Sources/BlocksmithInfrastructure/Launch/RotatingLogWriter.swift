import Foundation
import BlocksmithDomain

/// Actor managing per-launch log file creation, chronological rotation, and safe UTF-8 line writes.
actor RotatingLogWriter {
    let logFileURL: URL
    private var fileHandle: FileHandle?

    init(
        logDirectoryURL: URL,
        retainedLogFiles: Int,
        instanceName: String,
        versionID: String
    ) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: logDirectoryURL, withIntermediateDirectories: true)

        // Retain at most `retainedCount - 1` existing log files before adding this launch's log.
        let keepBeforeNew = max(0, max(1, retainedLogFiles) - 1)
        Self.pruneOldLogs(in: logDirectoryURL, keepingNewest: keepBeforeNew, fileManager: fileManager)

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let stamp = formatter.string(from: Date())
        let shortID = UUID().uuidString.prefix(6).lowercased()

        let fileName = "launch-\(stamp)-\(shortID).log"
        let url = logDirectoryURL.appendingPathComponent(fileName, isDirectory: false)
        let header = "# Blocksmith Launch Log — \(instanceName) (Minecraft \(versionID))\n"
        try Data(header.utf8).write(to: url, options: .atomic)

        self.logFileURL = url
        self.fileHandle = try FileHandle(forWritingTo: url)
        _ = try? self.fileHandle?.seekToEnd()
    }

    func writeHeaderLine(_ text: String) {
        writeRawLine("[SYSTEM] \(text)")
    }

    func write(stream: ProcessOutputStream, line: String, timestamp: Date) {
        let tag = switch stream {
        case .stdout: "STDOUT"
        case .stderr: "STDERR"
        case .system: "SYSTEM"
        }
        let isoTimestamp = timestamp.formatted(.iso8601)
        writeRawLine("[\(isoTimestamp)] [\(tag)] \(line)")
    }

    func close() {
        try? fileHandle?.synchronize()
        try? fileHandle?.close()
        fileHandle = nil
    }

    private func writeRawLine(_ line: String) {
        guard let fileHandle else { return }
        let payload = Data((line + "\n").utf8)
        try? fileHandle.write(contentsOf: payload)
    }

    private static func pruneOldLogs(
        in directory: URL,
        keepingNewest count: Int,
        fileManager: FileManager
    ) {
        guard let items = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.creationDateKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        let logFiles = items
            .filter { $0.pathExtension.lowercased() == "log" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        let excess = logFiles.count - count
        guard excess > 0 else { return }
        for oldFile in logFiles.prefix(excess) {
            try? fileManager.removeItem(at: oldFile)
        }
    }
}
