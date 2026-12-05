import Foundation

/// Pure domain diff calculator for safe incremental modpack updates.
///
/// Compares the currently tracked managed files against a target archive while strictly
/// excluding player save directories (`saves/`) from removal.
public enum ModpackDiffCalculator: Sendable {
    public static func computeDiff(
        currentMetadata: ModpackMetadata,
        targetArchive: ParsedModpackArchive
    ) -> ModpackUpdateDiff {
        let previousByPath = Dictionary(
            currentMetadata.managedFiles.map { (normalize($0.relativePath), $0) },
            uniquingKeysWith: { _, latest in latest }
        )

        var targetPaths = Set<String>()
        var filesToAdd: [ModpackFileReference] = []
        var filesToUpdate: [ModpackFileReference] = []
        var unchangedCount = 0

        for targetFile in targetArchive.files where targetFile.required {
            let normalizedPath = normalize(targetFile.relativePath)
            targetPaths.insert(normalizedPath)

            guard let existing = previousByPath[normalizedPath] else {
                filesToAdd.append(targetFile)
                continue
            }

            if hashesMatch(existing: existing, target: targetFile) {
                unchangedCount += 1
            } else {
                filesToUpdate.append(targetFile)
            }
        }

        let filesToRemove = previousByPath.values
            .filter { !$0.isOverride }
            .map { normalize($0.relativePath) }
            .filter { path in
                !targetPaths.contains(path) && !isProtectedUserDataPath(path)
            }
            .sorted()

        return ModpackUpdateDiff(
            currentVersion: currentMetadata.versionName,
            targetVersion: targetArchive.versionName,
            targetGameVersion: targetArchive.gameVersion,
            targetLoader: targetArchive.loader,
            filesToAdd: filesToAdd,
            filesToUpdate: filesToUpdate,
            filesToRemove: filesToRemove,
            unchangedCount: unchangedCount
        )
    }

    private static func hashesMatch(existing: ModpackManagedFile, target: ModpackFileReference) -> Bool {
        if let existing512 = existing.sha512, let target512 = target.sha512 {
            return existing512 == target512
        }
        if let existing1 = existing.sha1, let target1 = target.sha1 {
            return existing1 == target1
        }
        return false
    }

    private static func normalize(_ relativePath: String) -> String {
        relativePath
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private static func isProtectedUserDataPath(_ normalizedPath: String) -> Bool {
        let lowercased = normalizedPath.lowercased()
        return lowercased == "saves" || lowercased.hasPrefix("saves/")
    }
}
