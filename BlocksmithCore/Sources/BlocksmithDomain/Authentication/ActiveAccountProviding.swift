import Foundation

/// Supplies an authenticated `LaunchPlayerProfile` for the active account during Minecraft launch.
public protocol ActiveAccountProviding: Sendable {
    func activeLaunchPlayerProfile() async throws -> LaunchPlayerProfile?
}
