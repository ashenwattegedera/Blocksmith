import XCTest
@testable import BlocksmithApplication
@testable import BlocksmithDomain

final class InstanceCoordinatorTests: XCTestCase {
    func testCreateInstanceAppliesSettingsMemoryAndSaves() async throws {
        var settings = LauncherSettings.default
        settings.defaultMinimumMemoryMB = 1024
        settings.defaultMaximumMemoryMB = 6144

        let instanceRepo = InMemoryInstanceRepository()
        let settingsRepo = InMemorySettingsRepository(settings: settings)
        let coordinator = InstanceCoordinator(
            repository: instanceRepo,
            settingsRepository: settingsRepo,
            logger: NoOpLogger()
        )

        let created = try await coordinator.createInstance(
            CreateInstanceRequest(
                name: "  Fabric Survival  ",
                gameVersion: " 1.21.4 ",
                loader: LoaderConfiguration(type: .fabric, version: "0.16.9")
            )
        )

        XCTAssertEqual(created.name, "Fabric Survival")
        XCTAssertEqual(created.gameVersion, "1.21.4")
        XCTAssertEqual(created.minimumMemoryMB, 1024)
        XCTAssertEqual(created.maximumMemoryMB, 6144)

        let listed = try await coordinator.listInstances()
        XCTAssertEqual(listed, [created])
    }

    func testCreateInstanceRejectsDuplicateNameCaseInsensitively() async throws {
        let instanceRepo = InMemoryInstanceRepository()
        let coordinator = InstanceCoordinator(
            repository: instanceRepo,
            settingsRepository: InMemorySettingsRepository(),
            logger: NoOpLogger()
        )

        _ = try await coordinator.createInstance(
            CreateInstanceRequest(name: "Vanilla Survival", gameVersion: "1.21.4")
        )

        do {
            _ = try await coordinator.createInstance(
                CreateInstanceRequest(name: "vanilla survival", gameVersion: "1.21.4")
            )
            XCTFail("Expected duplicateName error")
        } catch let error as InstanceError {
            XCTAssertEqual(error, .duplicateName("vanilla survival"))
        }
    }

    func testListInstancesSortsByLastPlayedThenCreatedAtThenName() async throws {
        let older = MinecraftInstance(
            name: "Alpha",
            gameVersion: "1.20.4",
            createdAt: Date(timeIntervalSince1970: 100),
            lastPlayedAt: nil
        )
        let newer = MinecraftInstance(
            name: "Beta",
            gameVersion: "1.21.4",
            createdAt: Date(timeIntervalSince1970: 200),
            lastPlayedAt: nil
        )
        let recentlyPlayed = MinecraftInstance(
            name: "Gamma",
            gameVersion: "1.21.4",
            createdAt: Date(timeIntervalSince1970: 50),
            lastPlayedAt: Date(timeIntervalSince1970: 500)
        )

        let repo = InMemoryInstanceRepository(initial: [older, newer, recentlyPlayed])
        let coordinator = InstanceCoordinator(
            repository: repo,
            settingsRepository: InMemorySettingsRepository(),
            logger: NoOpLogger()
        )

        let sorted = try await coordinator.listInstances()
        XCTAssertEqual(sorted.map(\.name), ["Gamma", "Beta", "Alpha"])
    }

    func testUpdateAndDeleteInstance() async throws {
        let coordinator = InstanceCoordinator(
            repository: InMemoryInstanceRepository(),
            settingsRepository: InMemorySettingsRepository(),
            logger: NoOpLogger()
        )

        var first = try await coordinator.createInstance(
            CreateInstanceRequest(name: "One", gameVersion: "1.21.4")
        )
        _ = try await coordinator.createInstance(
            CreateInstanceRequest(name: "Two", gameVersion: "1.21.4")
        )

        first.name = "One Renamed"
        let updated = try await coordinator.updateInstance(first)
        XCTAssertEqual(updated.name, "One Renamed")

        first.name = "two"
        do {
            _ = try await coordinator.updateInstance(first)
            XCTFail("Expected duplicateName error")
        } catch let error as InstanceError {
            XCTAssertEqual(error, .duplicateName("two"))
        }

        try await coordinator.deleteInstance(id: updated.id)
        let remaining = try await coordinator.listInstances()
        XCTAssertEqual(remaining.map(\.name), ["Two"])
    }
}

actor InMemoryInstanceRepository: InstanceRepository {
    private var storage: [UUID: MinecraftInstance] = [:]
    private let rootURL = URL(fileURLWithPath: "/tmp/blocksmith-inmemory-tests", isDirectory: true)

    init(initial: [MinecraftInstance] = []) {
        for item in initial {
            storage[item.id] = item
        }
    }

    func listInstances() async throws -> [MinecraftInstance] {
        Array(storage.values)
    }

    func loadInstance(id: UUID) async throws -> MinecraftInstance {
        guard let instance = storage[id] else {
            throw InstanceError.notFound(id)
        }
        return instance
    }

    func saveInstance(_ instance: MinecraftInstance) async throws {
        try instance.validate()
        storage[instance.id] = instance
    }

    func cloneInstance(sourceID: UUID, clonedInstance: MinecraftInstance) async throws {
        guard storage[sourceID] != nil else {
            throw InstanceError.notFound(sourceID)
        }
        try clonedInstance.validate()
        storage[clonedInstance.id] = clonedInstance
    }

    func deleteInstance(id: UUID) async throws {
        guard storage.removeValue(forKey: id) != nil else {
            throw InstanceError.notFound(id)
        }
    }

    nonisolated func gameDirectoryURL(for instance: MinecraftInstance) -> URL {
        rootURL
            .appendingPathComponent(instance.id.uuidString, isDirectory: true)
            .appendingPathComponent(instance.relativeGameDirectory, isDirectory: true)
    }
}

actor InMemorySettingsRepository: SettingsRepository {
    private var settings: LauncherSettings
    nonisolated let storageRootURL = URL(fileURLWithPath: "/tmp/blocksmith-inmemory-tests", isDirectory: true)

    init(settings: LauncherSettings = .default) {
        self.settings = settings
    }

    func loadSettings() async throws -> LauncherSettings {
        settings
    }

    func saveSettings(_ settings: LauncherSettings) async throws {
        try settings.validate()
        self.settings = settings
    }
}

struct NoOpLogger: AppLogging, Sendable {
    func debug(_ message: String, category: LogCategory) {}
    func info(_ message: String, category: LogCategory) {}
    func warning(_ message: String, category: LogCategory) {}
    func error(_ message: String, category: LogCategory) {}
}
