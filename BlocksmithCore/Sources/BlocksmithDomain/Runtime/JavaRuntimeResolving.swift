import Foundation

/// Discovers, probes, and selects compatible system Java runtimes without bundling JDKs.
public protocol JavaRuntimeResolving: Sendable {
    /// Discovers installed system Java runtimes via macOS runtime registration.
    func discoverRuntimes() async throws -> [JavaRuntime]

    /// Probes a specific `java` executable URL and returns its version, vendor, and architecture metadata.
    func inspectRuntime(at executableURL: URL) async throws -> JavaRuntime

    /// Resolves a runtime compatible with `requiredMajorVersion`, validating `overridePath` if provided.
    func resolveRuntime(
        requiredMajorVersion: Int,
        overridePath: URL?
    ) async throws -> JavaRuntime
}
