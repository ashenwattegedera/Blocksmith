import XCTest
@testable import Blocksmith
import BlocksmithDomain
import BlocksmithApplication

@MainActor
final class ModsViewModelTests: XCTestCase {
    func testLoadInstancesPreferringModdedSearchAndInstall() async {
        let vanilla = MinecraftInstance(name: "Vanilla 1.21.4", gameVersion: "1.21.4")
        let fabric = MinecraftInstance(
            name: "Fabric 1.21.4",
            gameVersion: "1.21.4",
            loader: LoaderConfiguration(type: .fabric, version: "0.16.9")
        )
        let sodiumResult = ModSearchResult(
            provider: .modrinth,
            projectID: "sodium",
            slug: "sodium",
            title: "Sodium",
            summary: "Rendering engine",
            author: "jellysquid3",
            kind: .mod
        )

        let modCoordinator = MockModsCoordinator(searchResults: [sodiumResult])
        let viewModel = ModsViewModel(
            instanceCoordinator: ModsTestInstanceCoordinator(initial: [vanilla, fabric]),
            modCoordinator: modCoordinator
        )

        await viewModel.loadInstances()
        XCTAssertEqual(viewModel.selectedInstanceID, fabric.id)
        XCTAssertNil(viewModel.errorMessage)

        viewModel.searchQuery = "sodium"
        await viewModel.search()
        XCTAssertEqual(viewModel.searchResults.map(\.projectID), ["sodium"])

        let installed = await viewModel.install(sodiumResult)
        XCTAssertTrue(installed)
        XCTAssertEqual(viewModel.installedItems.map(\.filename), ["sodium-0.6.0.jar"])
        XCTAssertEqual(viewModel.installedProjectIDs, ["sodium"])
        XCTAssertNotNil(viewModel.statusMessage)
    }

    func testToggleUpdateRemoveAndErrorSurfacing() async {
        let fabric = MinecraftInstance(
            name: "Fabric 1.21.4",
            gameVersion: "1.21.4",
            loader: LoaderConfiguration(type: .fabric, version: "0.16.9")
        )
        let initialItem = InstalledContentItem(
            kind: .mod,
            filename: "iris.jar",
            isEnabled: true,
            fileSizeBytes: 2048,
            record: InstalledContentRecord(
                kind: .mod,
                baseFilename: "iris.jar",
                provider: .modrinth,
                projectID: "iris",
                projectName: "Iris Shaders",
                versionID: "v1",
                versionNumber: "1.8.0"
            )
        )
        let updateVersion = ModProjectVersion(
            id: "v2",
            provider: .modrinth,
            projectID: "iris",
            name: "Iris 1.8.1",
            versionNumber: "1.8.1",
            files: [ModReleaseFile(filename: "iris-1.8.1.jar", url: URL(string: "https://example.test/iris.jar"))]
        )

        let modCoordinator = MockModsCoordinator(
            installed: [initialItem],
            updateVersion: updateVersion
        )
        let viewModel = ModsViewModel(
            instanceCoordinator: ModsTestInstanceCoordinator(initial: [fabric]),
            modCoordinator: modCoordinator
        )

        await viewModel.loadInstances()
        XCTAssertEqual(viewModel.installedItems.count, 1)

        await viewModel.toggleEnabled(viewModel.installedItems[0], enabled: false)
        XCTAssertEqual(viewModel.installedItems[0].filename, "iris.jar.disabled")
        XCTAssertFalse(viewModel.installedItems[0].isEnabled)

        await viewModel.checkForUpdates()
        XCTAssertEqual(viewModel.installedItems[0].availableUpdate?.id, "v2")

        let didUpdate = await viewModel.update(viewModel.installedItems[0])
        XCTAssertTrue(didUpdate)
        XCTAssertEqual(viewModel.installedItems[0].filename, "iris-1.8.1.jar.disabled")
        XCTAssertNil(viewModel.installedItems[0].availableUpdate)

        await viewModel.remove(viewModel.installedItems[0])
        XCTAssertTrue(viewModel.installedItems.isEmpty)

        // Unconfigured provider surfaces error without crashing
        await modCoordinator.setFailure(.curseForgeAPIKeyMissing)
        await viewModel.search()
        XCTAssertEqual(viewModel.errorMessage, ModError.curseForgeAPIKeyMissing.localizedDescription)
    }

    func testInstalledFilterAndSearchScopeChange() async {
        let fabric = MinecraftInstance(
            name: "Fabric 1.21.4",
            gameVersion: "1.21.4",
            loader: LoaderConfiguration(type: .fabric, version: "0.16.9")
        )
        let vanilla = MinecraftInstance(name: "Vanilla 1.21.4", gameVersion: "1.21.4")

        let irisItem = InstalledContentItem(
            kind: .mod,
            filename: "iris-mc1.21.4.jar",
            isEnabled: true,
            fileSizeBytes: 2048,
            record: InstalledContentRecord(
                kind: .mod,
                baseFilename: "iris-mc1.21.4.jar",
                provider: .modrinth,
                projectID: "iris",
                projectName: "Iris Shaders",
                versionID: "v1",
                versionNumber: "1.8.0"
            )
        )
        let sodiumItem = InstalledContentItem(
            kind: .mod,
            filename: "sodium-fabric.jar",
            isEnabled: true,
            fileSizeBytes: 4096,
            record: InstalledContentRecord(
                kind: .mod,
                baseFilename: "sodium-fabric.jar",
                provider: .modrinth,
                projectID: "sodium",
                projectName: "Sodium",
                versionID: "v1",
                versionNumber: "0.6.0"
            )
        )
        let searchResult = ModSearchResult(
            provider: .modrinth,
            projectID: "iris",
            slug: "iris",
            title: "Iris Shaders",
            summary: "Modern shaders mod",
            author: "coderbot",
            kind: .mod
        )

        let modCoordinator = MockModsCoordinator(
            searchResults: [searchResult],
            installed: [irisItem, sodiumItem]
        )
        let viewModel = ModsViewModel(
            instanceCoordinator: ModsTestInstanceCoordinator(initial: [fabric, vanilla]),
            modCoordinator: modCoordinator
        )

        await viewModel.loadInstances()
        XCTAssertEqual(viewModel.filteredInstalledItems.count, 2)

        viewModel.installedFilterQuery = "   "
        XCTAssertEqual(viewModel.filteredInstalledItems.count, 2)

        // Matches displayName case-insensitively
        viewModel.installedFilterQuery = "SHADER"
        XCTAssertEqual(viewModel.filteredInstalledItems.map(\.baseFilename), ["iris-mc1.21.4.jar"])

        // Matches filename case-insensitively
        viewModel.installedFilterQuery = "FABRIC"
        XCTAssertEqual(viewModel.filteredInstalledItems.map(\.baseFilename), ["sodium-fabric.jar"])

        // Switching instance clears installedFilterQuery
        await viewModel.selectInstance(vanilla.id)
        XCTAssertEqual(viewModel.installedFilterQuery, "")
        await viewModel.selectInstance(fabric.id)

        // Search and then clear stale results when query is empty
        viewModel.searchQuery = "iris"
        await viewModel.search()
        XCTAssertEqual(viewModel.searchResults.count, 1)

        viewModel.searchQuery = "  "
        await viewModel.handleSearchScopeChanged()
        XCTAssertTrue(viewModel.searchResults.isEmpty)

        // Non-empty query re-runs search when scope changes on a configured provider
        viewModel.searchQuery = "iris"
        viewModel.selectedKind = .shaderPack
        await viewModel.handleSearchScopeChanged()
        let recorded = await modCoordinator.searchCallCount
        XCTAssertEqual(recorded, 2)
        XCTAssertEqual(viewModel.searchResults.count, 1)

        // Unconfigured provider clears stale results without triggering search
        viewModel.selectedProvider = .curseforge
        await viewModel.handleSearchScopeChanged()
        let recordedAfterUnconfigured = await modCoordinator.searchCallCount
        XCTAssertEqual(recordedAfterUnconfigured, 2)
        XCTAssertTrue(viewModel.searchResults.isEmpty)
        XCTAssertNil(viewModel.errorMessage)
    }
}

private actor MockModsCoordinator: ModCoordinating {
    private var configuredProviders: Set<ModProviderType> = [.modrinth]
    private var cannedSearchResults: [ModSearchResult]
    private var installedStorage: [InstalledContentItem]
    private var updateVersion: ModProjectVersion?
    private var forcedError: ModError?
    private(set) var searchCallCount = 0

    init(
        searchResults: [ModSearchResult] = [],
        installed: [InstalledContentItem] = [],
        updateVersion: ModProjectVersion? = nil
    ) {
        self.cannedSearchResults = searchResults
        self.installedStorage = installed
        self.updateVersion = updateVersion
    }

    func setFailure(_ error: ModError?) {
        forcedError = error
    }

    nonisolated func isProviderConfigured(_ provider: ModProviderType) -> Bool {
        provider == .modrinth
    }

    func search(_ query: ModSearchQuery) async throws -> [ModSearchResult] {
        searchCallCount += 1
        if let forcedError { throw forcedError }
        return cannedSearchResults
    }

    func compatibleVersions(
        for project: ModSearchResult,
        instance: MinecraftInstance
    ) async throws -> [ModProjectVersion] {
        []
    }

    func listInstalledContent(
        for instance: MinecraftInstance,
        kind: ContentKind
    ) async throws -> [InstalledContentItem] {
        if let forcedError { throw forcedError }
        return installedStorage.filter { $0.kind == kind }
    }

    func install(
        project: ModSearchResult,
        version: ModProjectVersion?,
        into instance: MinecraftInstance
    ) async throws -> [InstalledContentItem] {
        if let forcedError { throw forcedError }
        let filename = "\(project.slug)-0.6.0.jar"
        let item = InstalledContentItem(
            kind: project.kind,
            filename: filename,
            isEnabled: true,
            fileSizeBytes: 1024,
            record: InstalledContentRecord(
                kind: project.kind,
                baseFilename: filename,
                provider: project.provider,
                projectID: project.projectID,
                projectName: project.title,
                versionID: version?.id ?? "v1",
                versionNumber: version?.versionNumber ?? "0.6.0"
            )
        )
        installedStorage.append(item)
        return installedStorage
    }

    func toggleEnabled(
        _ item: InstalledContentItem,
        enabled: Bool,
        in instance: MinecraftInstance
    ) async throws -> InstalledContentItem {
        let nextFilename = try ContentFilenameValidator.toggledFilename(from: item.filename, enabled: enabled)
        let updated = InstalledContentItem(
            kind: item.kind,
            filename: nextFilename,
            isEnabled: enabled,
            fileSizeBytes: item.fileSizeBytes,
            record: item.record,
            availableUpdate: item.availableUpdate
        )
        if let idx = installedStorage.firstIndex(where: { $0.id == item.id }) {
            installedStorage[idx] = updated
        }
        return updated
    }

    func remove(_ item: InstalledContentItem, from instance: MinecraftInstance) async throws {
        installedStorage.removeAll { $0.id == item.id }
    }

    func checkForUpdates(
        for instance: MinecraftInstance,
        kind: ContentKind
    ) async throws -> [InstalledContentItem] {
        installedStorage = installedStorage.map { item in
            var copy = item
            copy.availableUpdate = updateVersion
            return copy
        }
        return installedStorage
    }

    func update(
        _ item: InstalledContentItem,
        to version: ModProjectVersion,
        in instance: MinecraftInstance
    ) async throws -> InstalledContentItem {
        let baseName = version.primaryFile?.filename ?? item.baseFilename
        let targetFilename = item.isEnabled ? baseName : "\(baseName).disabled"
        let updated = InstalledContentItem(
            kind: item.kind,
            filename: targetFilename,
            isEnabled: item.isEnabled,
            fileSizeBytes: item.fileSizeBytes,
            record: InstalledContentRecord(
                kind: item.kind,
                baseFilename: baseName,
                provider: item.record?.provider ?? .modrinth,
                projectID: item.record?.projectID ?? version.projectID,
                projectName: item.record?.projectName ?? version.name,
                versionID: version.id,
                versionNumber: version.versionNumber
            ),
            availableUpdate: nil
        )
        if let idx = installedStorage.firstIndex(where: { $0.id == item.id }) {
            installedStorage[idx] = updated
        }
        return updated
    }
}

private actor ModsTestInstanceCoordinator: InstanceCoordinating {
    private var storage: [MinecraftInstance]

    init(initial: [MinecraftInstance] = []) {
        self.storage = initial
    }

    func listInstances() async throws -> [MinecraftInstance] { storage }
    func loadInstance(id: UUID) async throws -> MinecraftInstance {
        guard let found = storage.first(where: { $0.id == id }) else {
            throw InstanceError.notFound(id)
        }
        return found
    }
    func createInstance(_ request: CreateInstanceRequest) async throws -> MinecraftInstance {
        MinecraftInstance(name: request.name, gameVersion: request.gameVersion, loader: request.loader)
    }
    func updateInstance(_ instance: MinecraftInstance) async throws -> MinecraftInstance { instance }
    func deleteInstance(id: UUID) async throws {}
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
