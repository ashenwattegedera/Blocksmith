import Foundation

/// Pure domain dependency resolver computing an ordered, deduplicated install graph for required dependencies.
public enum ModDependencyResolver: Sendable {
    public static func resolveRequiredGraph(
        rootVersion: ModProjectVersion,
        installedProjectIDs: Set<String> = [],
        resolveDependency: @Sendable (_ projectID: String, _ versionID: String?) async throws -> ModProjectVersion
    ) async throws -> [ModProjectVersion] {
        var ordered: [ModProjectVersion] = []
        var completedProjects = Set<String>()
        var activeStack: [String] = []
        var activeSet = Set<String>()

        func visit(_ version: ModProjectVersion, isRoot: Bool) async throws {
            if activeSet.contains(version.projectID) {
                throw ModError.cyclicDependency(activeStack + [version.projectID])
            }
            if completedProjects.contains(version.projectID) {
                return
            }
            if !isRoot && installedProjectIDs.contains(version.projectID) {
                completedProjects.insert(version.projectID)
                return
            }

            activeStack.append(version.projectID)
            activeSet.insert(version.projectID)
            defer {
                activeSet.remove(version.projectID)
                activeStack.removeLast()
            }

            for dependency in version.dependencies where dependency.dependencyType == .required {
                if activeSet.contains(dependency.projectID) {
                    throw ModError.cyclicDependency(activeStack + [dependency.projectID])
                }
                if completedProjects.contains(dependency.projectID) || installedProjectIDs.contains(dependency.projectID) {
                    continue
                }

                let resolvedDep: ModProjectVersion
                do {
                    resolvedDep = try await resolveDependency(dependency.projectID, dependency.versionID)
                } catch let modError as ModError {
                    throw modError
                } catch {
                    throw ModError.dependencyResolutionFailed(
                        projectID: dependency.projectID,
                        reason: error.localizedDescription
                    )
                }

                try await visit(resolvedDep, isRoot: false)
            }

            completedProjects.insert(version.projectID)
            ordered.append(version)
        }

        try await visit(rootVersion, isRoot: true)
        return ordered
    }
}
