import XCTest
@testable import Blocksmith
import BlocksmithDomain
import BlocksmithApplication

@MainActor
final class LibraryViewModelTests: XCTestCase {
    func testLoadAndFilterByCategoryAndSearch() async {
        let vanilla = MinecraftInstance(name: "Vanilla Survival", gameVersion: "1.21.4")
        let fabric = MinecraftInstance(
            name: "Fabric Builders",
            gameVersion: "1.21.4",
            loader: LoaderConfiguration(type: .fabric, version: "0.16.9")
        )
        let neoforge = MinecraftInstance(
            name: "Tech Pack",
            gameVersion: "1.20.4",
            loader: LoaderConfiguration(type: .neoforge, version: "20.4.237")
        )

        let coordinator = MockInstanceCoordinator(initial: [vanilla, fabric, neoforge])
        let viewModel = LibraryViewModel(instanceCoordinator: coordinator)

        await viewModel.loadInstances()

        XCTAssertEqual(viewModel.instances.count, 3)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(viewModel.filteredInstances(for: .libraryAll).map(\.name), ["Vanilla Survival", "Fabric Builders", "Tech Pack"])
        XCTAssertEqual(viewModel.filteredInstances(for: .libraryVanilla).map(\.name), ["Vanilla Survival"])
        XCTAssertEqual(viewModel.filteredInstances(for: .libraryModded).map(\.name), ["Fabric Builders", "Tech Pack"])
        XCTAssertTrue(viewModel.filteredInstances(for: .libraryModpacks).isEmpty)

        viewModel.searchText = "1.20.4"
        XCTAssertEqual(viewModel.filteredInstances(for: .libraryAll).map(\.name), ["Tech Pack"])

        viewModel.searchText = "fabric"
        XCTAssertEqual(viewModel.filteredInstances(for: .libraryAll).map(\.name), ["Fabric Builders"])
    }

    func testCreateAndDeleteInstanceUpdatesList() async {
        let coordinator = MockInstanceCoordinator()
        let viewModel = LibraryViewModel(instanceCoordinator: coordinator)

        let created = await viewModel.createInstance(
            name: "Creative Test",
            gameVersion: "1.21.4",
            loader: nil
        )
        XCTAssertTrue(created)
        XCTAssertEqual(viewModel.instances.map(\.name), ["Creative Test"])
        XCTAssertNil(viewModel.errorMessage)

        let instance = viewModel.instances[0]
        await viewModel.deleteInstance(instance)
        XCTAssertTrue(viewModel.instances.isEmpty)
        XCTAssertNil(viewModel.errorMessage)
    }

    func testOpenGameFolderInvokesFileOpenerAndSurfacesError() async {
        let fabric = MinecraftInstance(name: "Fabric Builders", gameVersion: "1.21.4")
        let coordinator = MockInstanceCoordinator(initial: [fabric])
        let opener = MockFileSystemOpener()
        let viewModel = LibraryViewModel(instanceCoordinator: coordinator, fileOpener: opener)

        await viewModel.loadInstances()
        viewModel.openGameFolder(for: fabric)
        XCTAssertEqual(opener.openedDirectories, [viewModel.gameDirectoryURL(for: fabric)])
        XCTAssertNil(viewModel.errorMessage)

        opener.forcedError = StorageError.ioFailure(path: "/tmp/missing", reason: "Finder unavailable")
        viewModel.openGameFolder(for: fabric)
        XCTAssertEqual(
            viewModel.errorMessage,
            StorageError.ioFailure(path: "/tmp/missing", reason: "Finder unavailable").localizedDescription
        )
    }

    func testCreateInstanceFailureSurfacesErrorMessage() async {
        let coordinator = MockInstanceCoordinator()
        let viewModel = LibraryViewModel(instanceCoordinator: coordinator)

        let succeeded = await viewModel.createInstance(
            name: "   ",
            gameVersion: "1.21.4",
            loader: nil
        )
        XCTAssertFalse(succeeded)
        XCTAssertNotNil(viewModel.errorMessage)
    }

    func testSortOrderAndLayoutModeAndLaunchNotice() async {
        let older = MinecraftInstance(name: "Zeta", gameVersion: "1.20.4")
        let newer = MinecraftInstance(name: "Alpha", gameVersion: "1.21.4")
        let coordinator = MockInstanceCoordinator(initial: [older, newer])
        let viewModel = LibraryViewModel(instanceCoordinator: coordinator)

        await viewModel.loadInstances()

        XCTAssertEqual(viewModel.layoutMode, .grid)
        viewModel.layoutMode = .list
        XCTAssertEqual(viewModel.layoutMode, .list)

        viewModel.sortOrder = .name
        XCTAssertEqual(viewModel.filteredInstances(for: .libraryAll).map(\.name), ["Alpha", "Zeta"])

        viewModel.sortOrder = .version
        XCTAssertEqual(viewModel.filteredInstances(for: .libraryAll).map(\.gameVersion), ["1.21.4", "1.20.4"])

        let updatedResult = await viewModel.updateInstance(
            MinecraftInstance(
                id: older.id,
                name: "Beta",
                gameVersion: older.gameVersion,
                createdAt: older.createdAt
            )
        )
        XCTAssertTrue(updatedResult)
        XCTAssertEqual(viewModel.selectedInstanceID, older.id)

        let directory = viewModel.gameDirectoryURL(for: older)
        XCTAssertTrue(directory.path.contains(older.id.uuidString))

        viewModel.requestLaunch(newer)
        XCTAssertNotNil(viewModel.launchNoticeMessage)
    }

    func testCreateRequestCloneExportImportAndVersionLoading() async {
        let coordinator = MockInstanceCoordinator()
        let viewModel = LibraryViewModel(instanceCoordinator: coordinator)

        let created = await viewModel.createInstance(
            CreateInstanceRequest(
                name: "Custom Memory Pack",
                gameVersion: "1.21.4",
                loader: nil,
                minimumMemoryMB: 1024,
                maximumMemoryMB: 8192,
                iconName: "flame.fill"
            )
        )
        XCTAssertTrue(created)
        XCTAssertEqual(viewModel.instances.first?.maximumMemoryMB, 8192)
        XCTAssertEqual(viewModel.instances.first?.iconName, "flame.fill")

        let source = viewModel.instances[0]
        let cloned = await viewModel.cloneInstance(source)
        XCTAssertEqual(cloned?.name, "Custom Memory Pack Copy")
        XCTAssertEqual(viewModel.instances.count, 2)
        XCTAssertNotNil(viewModel.statusMessage)

        let exportURL = URL(fileURLWithPath: "/tmp/\(viewModel.suggestedExportFileName(for: source))")
        let didExport = await viewModel.exportInstance(source, to: exportURL)
        XCTAssertTrue(didExport)
        XCTAssertEqual(exportURL.lastPathComponent, "Custom-Memory-Pack.blocksmith.zip")

        let imported = await viewModel.importInstance(from: exportURL)
        XCTAssertEqual(imported?.name, "Custom-Memory-Pack.blocksmith")
        XCTAssertEqual(viewModel.instances.count, 3)

        await viewModel.loadAvailableVersions()
        XCTAssertTrue(viewModel.availableVersions.isEmpty)
    }

    func testAvailableLoaderVersionsQueriesModLoaderCoordinator() async {
        let loaderCoordinator = MockLibraryModLoaderCoordinator(versions: [
            LoaderVersion(loaderType: .quilt, version: "0.27.1", gameVersion: "1.21.4", isRecommended: true),
        ])
        let viewModel = LibraryViewModel(
            instanceCoordinator: MockInstanceCoordinator(),
            modLoaderCoordinator: loaderCoordinator
        )

        let quiltVersions = await viewModel.availableLoaderVersions(for: .quilt, minecraftVersion: "1.21.4")
        XCTAssertEqual(quiltVersions.map(\.version), ["0.27.1"])

        let vanillaVersions = await viewModel.availableLoaderVersions(for: .vanilla, minecraftVersion: "1.21.4")
        XCTAssertTrue(vanillaVersions.isEmpty)
    }
}

private struct MockLibraryModLoaderCoordinator: ModLoaderCoordinating {
    let versions: [LoaderVersion]
    var supportedLoaders: [LoaderConfiguration.LoaderType] { [.vanilla, .quilt] }

    func availableVersions(
        for loaderType: LoaderConfiguration.LoaderType,
        minecraftVersion: String,
        forceRefresh: Bool
    ) async throws -> [LoaderVersion] {
        versions.filter { $0.loaderType == loaderType && $0.gameVersion == minecraftVersion }
    }
}

actor MockInstanceCoordinator: InstanceCoordinating {
    private var storage: [MinecraftInstance]

    init(initial: [MinecraftInstance] = []) {
        self.storage = initial
    }

    func listInstances() async throws -> [MinecraftInstance] {
        storage
    }

    func loadInstance(id: UUID) async throws -> MinecraftInstance {
        guard let found = storage.first(where: { $0.id == id }) else {
            throw InstanceError.notFound(id)
        }
        return found
    }

    func createInstance(_ request: CreateInstanceRequest) async throws -> MinecraftInstance {
        let trimmed = request.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let instance = MinecraftInstance(
            name: trimmed,
            gameVersion: request.gameVersion,
            loader: request.loader,
            minimumMemoryMB: request.minimumMemoryMB ?? MinecraftInstance.defaultMinimumMemoryMB,
            maximumMemoryMB: request.maximumMemoryMB ?? MinecraftInstance.defaultMaximumMemoryMB,
            iconName: request.iconName
        )
        try instance.validate()
        if storage.contains(where: { $0.name.compare(trimmed, options: .caseInsensitive) == .orderedSame }) {
            throw InstanceError.duplicateName(trimmed)
        }
        storage.append(instance)
        return instance
    }

    func updateInstance(_ instance: MinecraftInstance) async throws -> MinecraftInstance {
        try instance.validate()
        guard let index = storage.firstIndex(where: { $0.id == instance.id }) else {
            throw InstanceError.notFound(instance.id)
        }
        storage[index] = instance
        return instance
    }

    func deleteInstance(id: UUID) async throws {
        guard let index = storage.firstIndex(where: { $0.id == id }) else {
            throw InstanceError.notFound(id)
        }
        storage.remove(at: index)
    }

    func cloneInstance(id: UUID, newName: String?) async throws -> MinecraftInstance {
        let source = try await loadInstance(id: id)
        let cloned = MinecraftInstance(
            name: newName ?? "\(source.name) Copy",
            gameVersion: source.gameVersion,
            loader: source.loader,
            minimumMemoryMB: source.minimumMemoryMB,
            maximumMemoryMB: source.maximumMemoryMB,
            iconName: source.iconName
        )
        storage.append(cloned)
        return cloned
    }

    func exportInstance(id: UUID, to destinationURL: URL, options: InstanceExportOptions) async throws -> URL {
        _ = try await loadInstance(id: id)
        return destinationURL
    }

    func importInstance(from archiveURL: URL, nameOverride: String?) async throws -> MinecraftInstance {
        let imported = MinecraftInstance(
            name: nameOverride ?? archiveURL.deletingPathExtension().lastPathComponent,
            gameVersion: "1.21.4"
        )
        storage.append(imported)
        return imported
    }

    func availableMinecraftVersions(forceRefresh: Bool) async throws -> [VersionManifest.Summary] {
        []
    }

    nonisolated func gameDirectoryURL(for instance: MinecraftInstance) -> URL {
        URL(fileURLWithPath: "/tmp/blocksmith-app-tests/\(instance.id.uuidString)/minecraft", isDirectory: true)
    }
}

private final class MockFileSystemOpener: FileSystemOpening, @unchecked Sendable {
    var openedDirectories: [URL] = []
    var forcedError: Error?

    func openDirectory(at url: URL) throws {
        if let forcedError {
            throw forcedError
        }
        openedDirectories.append(url)
    }

    func openFile(at url: URL) throws {
        if let forcedError {
            throw forcedError
        }
    }
}
