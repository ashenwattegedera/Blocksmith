import Foundation

/// Pure selection logic matching discovered or overridden Java runtimes against Mojang's version requirement.
public enum JavaRuntimeSelector: Sendable {
    /// Selects the highest-priority compatible runtime for `requiredMajorVersion`.
    ///
    /// Priority order:
    /// 1. Explicit `overrideRuntime` (must satisfy compatibility check or fail loudly).
    /// 2. Exact major version match (`majorVersion == requiredMajorVersion`).
    /// 3. Native Apple Silicon architecture (`arm64` / `universal`) over Rosetta 2 (`x86_64`).
    /// 4. Newest patch version string, breaking ties deterministically by path.
    public static func select(
        requiredMajorVersion: Int,
        discovered: [JavaRuntime],
        overrideRuntime: JavaRuntime? = nil
    ) throws -> JavaRuntime {
        if let overrideRuntime {
            guard overrideRuntime.isCompatible(withRequiredMajorVersion: requiredMajorVersion) else {
                throw JavaRuntimeError.incompatibleVersion(
                    path: overrideRuntime.executableURL.path,
                    foundMajor: overrideRuntime.majorVersion,
                    requiredMajor: requiredMajorVersion
                )
            }
            return overrideRuntime
        }

        let compatible = discovered.filter {
            $0.isCompatible(withRequiredMajorVersion: requiredMajorVersion)
        }

        guard !compatible.isEmpty else {
            let foundMajors = Array(Set(discovered.map(\.majorVersion))).sorted()
            throw JavaRuntimeError.noCompatibleRuntimeFound(
                requiredMajor: requiredMajorVersion,
                discoveredVersions: foundMajors
            )
        }

        return compatible.sorted { lhs, rhs in
            comparePriority(lhs, rhs, requiredMajorVersion: requiredMajorVersion)
        }[0]
    }

    /// Deterministic display ordering for UI runtime pickers (Apple Silicon first, newest major first).
    public static func sortForDisplay(_ runtimes: [JavaRuntime]) -> [JavaRuntime] {
        runtimes.sorted { lhs, rhs in
            if lhs.architecture.supportsAppleSiliconNative != rhs.architecture.supportsAppleSiliconNative {
                return lhs.architecture.supportsAppleSiliconNative && !rhs.architecture.supportsAppleSiliconNative
            }
            if lhs.majorVersion != rhs.majorVersion {
                return lhs.majorVersion > rhs.majorVersion
            }
            let versionOrder = lhs.versionString.localizedStandardCompare(rhs.versionString)
            if versionOrder != .orderedSame {
                return versionOrder == .orderedDescending
            }
            return lhs.executableURL.path < rhs.executableURL.path
        }
    }

    private static func comparePriority(
        _ lhs: JavaRuntime,
        _ rhs: JavaRuntime,
        requiredMajorVersion: Int
    ) -> Bool {
        let lhsExact = lhs.majorVersion == requiredMajorVersion
        let rhsExact = rhs.majorVersion == requiredMajorVersion
        if lhsExact != rhsExact {
            return lhsExact && !rhsExact
        }

        if lhs.architecture.supportsAppleSiliconNative != rhs.architecture.supportsAppleSiliconNative {
            return lhs.architecture.supportsAppleSiliconNative && !rhs.architecture.supportsAppleSiliconNative
        }

        let versionOrder = lhs.versionString.localizedStandardCompare(rhs.versionString)
        if versionOrder != .orderedSame {
            return versionOrder == .orderedDescending
        }

        return lhs.executableURL.path < rhs.executableURL.path
    }
}
