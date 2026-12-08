import XCTest
@testable import Blocksmith
import BlocksmithDomain
import BlocksmithApplication

@MainActor
final class ModpackLibraryViewModelTests: XCTestCase {
    func testModpacksCategoryFilterDragDropSearchInstallUpdateAndMrpackExport() async throws {
        let vanilla = MinecraftInstance(name: "Vanilla", gameVersion: "1.21.4")
        let packInstance = MinecraftInstance(
            name: "Existing Pack",
            gameVersion: "1.21.4",
            loader: LoaderConfiguration(type: .fabric, version: "0.16.9"),
            modpack: ModpackMetadata(
                provider: .modrinth,
                format: .modrinthMrpack,
                projectID: "pack-existing",
                versionID: "v1",
                versionName: "1.0.0",
                packName: "Existing Pack"
            )
        )

        let instanceCoordinator = ModpackTestInstanceCoordinator(initial: [vanilla, packInstance])
        let modpackCoordinator = MockModpackCoordinator(instanceCoordinator: instanceCoordinator)
        let viewModel = LibraryViewModel(
            instanceCoordinator: instanceCoordinator,
            modpackCoordinator: modpackCoordinator
        )

        await viewModel.loadInstances()
        XCTAssertEqual(viewModel.filteredInstances(for: .libraryModpacks).map(\.name), ["Existing Pack"])
        XCTAssertTrue(viewModel.isModpackProviderConfigured(.modrinth))

        // Drag-and-drop non-archive shows helpful error
        await viewModel.handleDroppedArchiveURLs([URL(fileURLWithPath: "/tmp/notes.txt")])
        XCTAssertNotNil(viewModel.errorMessage)

        // Drag-and-drop .mrpack imports instance
        await viewModel.handleDroppedArchiveURLs([URL(fileURLWithPath: "/tmp/skyblock.mrpack")])
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertTrue(viewModel.instances.contains(where: { $0.name == "skyblock" && $0.isModpack }))

        // Search & install from ModpackBrowserSheet
        viewModel.modpackSearchQuery = "fabulously"
        await viewModel.searchModpacks()
        let modpack = try XCTUnwrap(viewModel.modpackSearchResults.first)
        XCTAssertEqual(modpack.projectID, "fo-pack")
        XCTAssertEqual(viewModel.installedInstanceCount(for: modpack), 0)

        let installedFirst = await viewModel.installModpack(modpack)
        XCTAssertTrue(installedFirst)
        XCTAssertTrue(viewModel.instances.contains(where: { $0.name == "Fabulously Optimized" }))
        XCTAssertEqual(viewModel.installedInstanceCount(for: modpack), 1)
        XCTAssertTrue(viewModel.installingModpackIDs.isEmpty)
        XCTAssertNil(viewModel.modpackInstallProgress[modpack.id])

        // Installing the same modpack again creates a separate instance and increments the count
        let installedSecond = await viewModel.installModpack(modpack)
        XCTAssertTrue(installedSecond)
        XCTAssertEqual(viewModel.installedInstanceCount(for: modpack), 2)

        // Check update & apply update
        await viewModel.checkModpackUpdate(for: packInstance)
        XCTAssertEqual(viewModel.availableModpackUpdates[packInstance.id]?.versionNumber, "2.0.0")

        let updated = await viewModel.applyModpackUpdate(for: packInstance)
        XCTAssertTrue(updated)
        XCTAssertNil(viewModel.availableModpackUpdates[packInstance.id])

        // Export .mrpack
        let exportURL = URL(fileURLWithPath: "/tmp/exported.mrpack")
        let exported = await viewModel.exportInstanceAsMrpack(packInstance, to: exportURL)
        XCTAssertTrue(exported)
        XCTAssertEqual(viewModel.suggestedMrpackFileName(for: packInstance), "Existing-Pack.mrpack")
    }
}

private actor MockModpackCoordinator: ModpackCoordinating {
    private let instanceCoordinator: ModpackTestInstanceCoordinator

    init(instanceCoordinator: ModpackTestInstanceCoordinator) {
        self.instanceCoordinator = instanceCoordinator
    }

    nonisolated func isProviderConfigured(_ provider: ModpackProviderType) -> Bool {
        provider == .modrinth
    }

    func search(query: String, provider: ModpackProviderType) async throws -> [Modpack] {
        [
            Modpack(
                provider: .modrinth,
                projectID: "fo-pack",
                slug: "fabulously-optimized",
                title: "Fabulously Optimized",
                summary: "Performance pack",
                author: "robotkoer",
                downloadCount: 1_000_000
            ),
        ]
    }

    func versions(for modpack: Modpack) async throws -> [ModpackVersion] {
        []
    }

    func importModpack(from archiveURL: URL, nameOverride: String?) async throws -> MinecraftInstance {
        let name = nameOverride ?? archiveURL.deletingPathExtension().lastPathComponent
        let created = MinecraftInstance(
            name: name,
            gameVersion: "1.21.4",
            loader: LoaderConfiguration(type: .fabric, version: "0.16.10"),
            modpack: ModpackMetadata(
                provider: .localArchive,
                format: .modrinthMrpack,
                versionName: "1.0.0",
                packName: name
            )
        )
        await instanceCoordinator.append(created)
        return created
    }

    func installModpack(_ modpack: Modpack, version: ModpackVersion?, nameOverride: String?) async throws -> MinecraftInstance {
        try await installModpack(modpack, version: version, nameOverride: nameOverride, progress: nil)
    }

    func installModpack(
        _ modpack: Modpack,
        version: ModpackVersion?,
        nameOverride: String?,
        progress: (@Sendable (ModpackInstallProgress) -> Void)?
    ) async throws -> MinecraftInstance {
        progress?(ModpackInstallProgress(stage: .downloadingArchive, fractionCompleted: 0.2))
        progress?(ModpackInstallProgress(stage: .downloadingFiles, fractionCompleted: 0.7, completedFiles: 3, totalFiles: 4))
        let existing = try await instanceCoordinator.listInstances()
        let baseName = nameOverride ?? modpack.title
        var candidate = baseName
        var suffix = 2
        while existing.contains(where: { $0.name == candidate }) {
            candidate = "\(baseName) (\(suffix))"
            suffix += 1
        }
        let created = MinecraftInstance(
            name: candidate,
            gameVersion: "1.21.4",
            loader: LoaderConfiguration(type: .fabric, version: "0.16.10"),
            modpack: ModpackMetadata(
                provider: modpack.provider,
                format: .modrinthMrpack,
                projectID: modpack.projectID,
                versionID: version?.id ?? "v-latest",
                versionName: version?.versionNumber ?? "1.0.0",
                packName: modpack.title,
                author: modpack.author
            )
        )
        await instanceCoordinator.append(created)
        progress?(ModpackInstallProgress(stage: .finalizing, fractionCompleted: 1.0))
        return created
    }

    func checkForUpdate(for instance: MinecraftInstance) async throws -> ModpackVersion? {
        ModpackVersion(
            id: "v2",
            provider: .modrinth,
            projectID: instance.modpack?.projectID ?? "pack",
            name: "2.0.0",
            versionNumber: "2.0.0",
            filename: "pack-2.0.0.mrpack"
        )
    }

    func previewUpdateDiff(for instance: MinecraftInstance, targetArchiveURL: URL) async throws -> ModpackUpdateDiff {
        ModpackUpdateDiff(
            currentVersion: "1.0.0",
            targetVersion: "2.0.0",
            targetGameVersion: "1.21.4",
            targetLoader: nil,
            filesToAdd: [],
            filesToUpdate: [],
            filesToRemove: [],
            unchangedCount: 0
        )
    }

    func updateModpack(for instanceID: UUID, to version: ModpackVersion) async throws -> MinecraftInstance {
        var existing = try await instanceCoordinator.loadInstance(id: instanceID)
        existing.modpack?.versionID = version.id
        existing.modpack?.versionName = version.versionNumber
        return try await instanceCoordinator.updateInstance(existing)
    }

    func updateModpack(for instanceID: UUID, fromArchiveURL: URL) async throws -> MinecraftInstance {
        try await instanceCoordinator.loadInstance(id: instanceID)
    }

    func exportModpack(instanceID: UUID, to destinationURL: URL, format: ModpackExportFormat) async throws -> URL {
        destinationURL
    }
}

private actor ModpackTestInstanceCoordinator: InstanceCoordinating {
    private var storage: [MinecraftInstance]

    init(initial: [MinecraftInstance] = []) {
        self.storage = initial
    }

    func append(_ instance: MinecraftInstance) {
        storage.append(instance)
    }

    func listInstances() async throws -> [MinecraftInstance] { storage }

    func loadInstance(id: UUID) async throws -> MinecraftInstance {
        guard let match = storage.first(where: { $0.id == id }) else {
            throw InstanceError.notFound(id)
        }
        return match
    }

    func createInstance(_ request: CreateInstanceRequest) async throws -> MinecraftInstance {
        let created = MinecraftInstance(name: request.name, gameVersion: request.gameVersion, loader: request.loader)
        storage.append(created)
        return created
    }

    func updateInstance(_ instance: MinecraftInstance) async throws -> MinecraftInstance {
        if let index = storage.firstIndex(where: { $0.id == instance.id }) {
            storage[index] = instance
        }
        return instance
    }

    func deleteInstance(id: UUID) async throws {
        storage.removeAll { $0.id == id }
    }

    func cloneInstance(id: UUID, newName: String?) async throws -> MinecraftInstance {
        let source = try await loadInstance(id: id)
        return MinecraftInstance(name: newName ?? source.name, gameVersion: source.gameVersion)
    }

    func exportInstance(id: UUID, to destinationURL: URL, options: InstanceExportOptions) async throws -> URL {
        destinationURL
    }

    func importInstance(from archiveURL: URL, nameOverride: String?) async throws -> MinecraftInstance {
        MinecraftInstance(name: nameOverride ?? "Imported", gameVersion: "1.21.4")
    }

    func availableMinecraftVersions(forceRefresh: Bool) async throws -> [VersionManifest.Summary] { [] }

    nonisolated func gameDirectoryURL(for instance: MinecraftInstance) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(instance.id.uuidString, isDirectory: true)
    }
}
