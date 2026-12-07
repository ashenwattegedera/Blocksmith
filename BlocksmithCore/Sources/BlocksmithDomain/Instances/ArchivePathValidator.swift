import Foundation

/// Pure security validator guarding ZIP extraction against Zip-slip path traversal,
/// Windows-style separators, drive letters, absolute paths, and symbolic links.
public enum ArchivePathValidator: Sendable {
    /// Validates raw archive member paths prior to extraction.
    public static func validateEntryPaths(_ paths: [String]) throws {
        for rawEntry in paths {
            let trimmed = rawEntry.trimmingCharacters(in: .newlines)
            if trimmed.trimmingCharacters(in: .whitespaces).isEmpty {
                continue
            }

            guard isSafeRelativePath(trimmed) else {
                throw InstanceError.unsafeArchiveEntry(path: trimmed)
            }
        }
    }

    /// Returns `true` when `path` is a non-empty relative path that cannot escape the directory it
    /// is appended to: no NUL bytes, backslashes, absolute or drive-letter prefixes, or `..` segments.
    public static func isSafeRelativePath(_ path: String) -> Bool {
        guard !path.isEmpty,
              !path.contains("\0"),
              !path.contains("\\"),
              !path.hasPrefix("/"),
              !hasWindowsDrivePrefix(path) else {
            return false
        }
        let segments = path.split(separator: "/", omittingEmptySubsequences: false)
        return !segments.contains("..")
    }

    /// Returns `true` when `name` can be used as exactly one path component (for example a version ID
    /// that becomes a directory name): non-empty, not `.` or `..`, and free of separators or NUL bytes.
    public static func isSafePathComponent(_ name: String) -> Bool {
        !name.isEmpty
            && name != "."
            && name != ".."
            && !name.contains("/")
            && !name.contains("\\")
            && !name.contains("\0")
    }

    /// Scans `unzip -Z` detailed listing lines and rejects any symbolic-link entries (`l...`).
    public static func validateZipInfoListing(_ zipInfoOutput: String) throws {
        for rawLine in zipInfoOutput.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            guard let firstToken = line.split(whereSeparator: \.isWhitespace).first else {
                continue
            }

            // Standard Info-ZIP `unzip -Z` entry lines start with Unix permissions (`-rw-r--r--`, `drwxr-xr-x`, `lrwxr-xr-x`).
            if firstToken.count == 10 && firstToken.hasPrefix("l") {
                throw InstanceError.unsafeArchiveEntry(path: line)
            }
        }
    }

    private static func hasWindowsDrivePrefix(_ path: String) -> Bool {
        let scalars = Array(path.unicodeScalars)
        guard scalars.count >= 2 else { return false }
        let isASCIILetter = (scalars[0].value >= 65 && scalars[0].value <= 90)
            || (scalars[0].value >= 97 && scalars[0].value <= 122)
        return isASCIILetter && scalars[1] == ":"
    }
}
