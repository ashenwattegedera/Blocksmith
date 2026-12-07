import Foundation
import Observation
import BlocksmithDomain
import BlocksmithApplication

/// Layout presentation options for the Library screen.
enum LibraryLayoutMode: String, CaseIterable, Sendable, Identifiable {
    case grid
    case list

    var id: String { rawValue }

    var title: String {
        switch self {
        case .grid: "Grid"
        case .list: "List"
        }
    }

    var systemImage: String {
        switch self {
        case .grid: "square.grid.2x2"
        case .list: "list.bullet"
        }
    }
}

/// Sort order options for displaying Library instances.
enum LibrarySortOrder: String, CaseIterable, Sendable, Identifiable {
    case recent
    case name
    case version

    var id: String { rawValue }

    var title: String {
        switch self {
        case .recent: "Recent"
        case .name: "Name"
        case .version: "Version"
        }
    }
}

/// Presentation state and intents for the Library screen.
@MainActor
@Observable
final class LibraryViewModel {
    private(set) var instances: [MinecraftInstance] = []
    private(set) var runningInstanceIDs: Set<UUID> = []
    private(set) var availableVersions: [VersionManifest.Summary] = []
    private(set) var isLoadingVersions = false
    private(set) var defaultMinimumMemoryMB: Int = MinecraftInstance.defaultMinimumMemoryMB
    private(set) var defaultMaximumMemoryMB: Int = MinecraftInstance.defaultMaximumMemoryMB
    private(set) var isLoading = false
    var layoutMode: LibraryLayoutMode = .grid
    var sortOrder: LibrarySortOrder = .recent
    var searchText = ""
    var selectedInstanceID: UUID?
    var errorMessage: String?
    var statusMessage: String?
    var launchNoticeMessage: String?
    var instancePendingDeletion: MinecraftInstance?
    var instanceBeingEdited: MinecraftInstance?
    var instancePendingExport: MinecraftInstance?
    var isPresentingNewInstanceSheet = false
    var isPresentingImportPicker = false
    var isPresentingModpackBrowser = false
    var isImportingModpack = false
    var isDropTargeted = false

    var modpackSearchProvider: ModpackProviderType = .modrinth
    var modpackSearchQuery = ""
    private(set) var modpackSearchResults: [Modpack] = []
    private(set) var isSearchingModpacks = false
    private(set) var installingModpackIDs: Set<String> = []
    private(set) var modpackInstallProgress: [String: ModpackInstallProgress] = [:]
    private(set) var archiveImportProgress: ModpackInstallProgress?
    private(set) var availableModpackUpdates: [UUID: ModpackVersion] = [:]
    private(set) var checkingUpdateInstanceID: UUID?
    private(set) var updatingModpackInstanceID: UUID?
    var instancePendingMrpackExport: MinecraftInstance?

    private let instanceCoordinator: InstanceCoordinating
    private let launchCoordinator: LaunchCoordinating?
    private let settingsCoordinator: SettingsCoordinating?
    private let modLoaderCoordinator: ModLoaderCoordinating?
    private let modCoordinator: ModCoordinating?
    private let modpackCoordinator: ModpackCoordinating?
    private let fileOpener: (any FileSystemOpening)?

    init(
        instanceCoordinator: InstanceCoordinating,
        launchCoordinator: LaunchCoordinating? = nil,
        settingsCoordinator: SettingsCoordinating? = nil,
        modLoaderCoordinator: ModLoaderCoordinating? = nil,
        modCoordinator: ModCoordinating? = nil,
        modpackCoordinator: ModpackCoordinating? = nil,
        fileOpener: (any FileSystemOpening)? = nil
    ) {
        self.instanceCoordinator = instanceCoordinator
        self.launchCoordinator = launchCoordinator
        self.settingsCoordinator = settingsCoordinator
        self.modLoaderCoordinator = modLoaderCoordinator
        self.modCoordinator = modCoordinator
        self.modpackCoordinator = modpackCoordinator
        self.fileOpener = fileOpener
    }

    var selectedInstance: MinecraftInstance? {
        guard let selectedInstanceID else { return nil }
        return instances.first { $0.id == selectedInstanceID }
    }

    func filteredInstances(for section: SidebarSection) -> [MinecraftInstance] {
        let categoryFiltered: [MinecraftInstance] = switch section {
        case .libraryAll:
            instances
        case .libraryVanilla:
            instances.filter { !$0.isModded }
        case .libraryModded:
            instances.filter(\.isModded)
        case .libraryModpacks:
            instances.filter(\.isModpack)
        case .downloads, .console, .accounts, .mods:
            []
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let searched: [MinecraftInstance]
        if query.isEmpty {
            searched = categoryFiltered
        } else {
            searched = categoryFiltered.filter { instance in
                instance.name.localizedCaseInsensitiveContains(query)
                    || instance.gameVersion.localizedCaseInsensitiveContains(query)
                    || (instance.loader?.type.displayName.localizedCaseInsensitiveContains(query) == true)
            }
        }

        return sortInstances(searched)
    }

    func loadInstances() async {
        isLoading = true
        defer { isLoading = false }
        do {
            instances = try await instanceCoordinator.listInstances()
            if let selectedInstanceID, !instances.contains(where: { $0.id == selectedInstanceID }) {
                self.selectedInstanceID = nil
            }
            await refreshRunningInstances()
            await loadCreationDefaults()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadCreationDefaults() async {
        guard let settingsCoordinator else { return }
        if let settings = try? await settingsCoordinator.loadSettings() {
            defaultMinimumMemoryMB = settings.defaultMinimumMemoryMB
            defaultMaximumMemoryMB = settings.defaultMaximumMemoryMB
        }
    }

    func loadAvailableVersions(forceRefresh: Bool = false) async {
        isLoadingVersions = true
        defer { isLoadingVersions = false }
        if let versions = try? await instanceCoordinator.availableMinecraftVersions(forceRefresh: forceRefresh) {
            availableVersions = versions
        }
    }

    func availableLoaderVersions(
        for loaderType: LoaderConfiguration.LoaderType,
        minecraftVersion: String,
        forceRefresh: Bool = false
    ) async -> [LoaderVersion] {
        guard loaderType.isModded, let modLoaderCoordinator else {
            return []
        }
        return (try? await modLoaderCoordinator.availableVersions(
            for: loaderType,
            minecraftVersion: minecraftVersion,
            forceRefresh: forceRefresh
        )) ?? []
    }

    func createInstance(
        name: String,
        gameVersion: String,
        loader: LoaderConfiguration? = nil
    ) async -> Bool {
        await createInstance(
            CreateInstanceRequest(
                name: name,
                gameVersion: gameVersion,
                loader: loader,
                iconName: loader?.isModded == true ? "puzzlepiece.extension.fill" : "cube.fill"
            )
        )
    }

    func createInstance(_ request: CreateInstanceRequest) async -> Bool {
        do {
            let created = try await instanceCoordinator.createInstance(request)
            instances = try await instanceCoordinator.listInstances()
            selectedInstanceID = created.id
            errorMessage = nil
            statusMessage = nil
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func cloneInstance(_ instance: MinecraftInstance, newName: String? = nil) async -> MinecraftInstance? {
        do {
            let cloned = try await instanceCoordinator.cloneInstance(id: instance.id, newName: newName)
            instances = try await instanceCoordinator.listInstances()
            selectedInstanceID = cloned.id
            errorMessage = nil
            statusMessage = "Cloned \"\(instance.name)\" as \"\(cloned.name)\"."
            return cloned
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func exportInstance(_ instance: MinecraftInstance, to destinationURL: URL) async -> Bool {
        do {
            let exportedURL = try await instanceCoordinator.exportInstance(
                id: instance.id,
                to: destinationURL,
                options: InstanceExportOptions()
            )
            errorMessage = nil
            statusMessage = "Exported \"\(instance.name)\" to \(exportedURL.lastPathComponent)."
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func importInstance(from archiveURL: URL, nameOverride: String? = nil) async -> MinecraftInstance? {
        do {
            let imported = try await instanceCoordinator.importInstance(from: archiveURL, nameOverride: nameOverride)
            instances = try await instanceCoordinator.listInstances()
            selectedInstanceID = imported.id
            errorMessage = nil
            statusMessage = "Imported \"\(imported.name)\" (Minecraft \(imported.gameVersion))."
            return imported
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func suggestedExportFileName(for instance: MinecraftInstance) -> String {
        "\(sanitizedFileStem(from: instance.name)).blocksmith.zip"
    }

    func suggestedMrpackFileName(for instance: MinecraftInstance) -> String {
        "\(sanitizedFileStem(from: instance.name)).mrpack"
    }

    func isModpackProviderConfigured(_ provider: ModpackProviderType) -> Bool {
        modpackCoordinator?.isProviderConfigured(provider) ?? false
    }

    func installedInstanceCount(for modpack: Modpack) -> Int {
        instances.filter { instance in
            instance.modpack?.provider == modpack.provider
                && instance.modpack?.projectID == modpack.projectID
        }.count
    }

    func importArchiveOrModpack(from url: URL, nameOverride: String? = nil) async -> MinecraftInstance? {
        guard let modpackCoordinator else {
            return await importInstance(from: url, nameOverride: nameOverride)
        }

        isImportingModpack = true
        archiveImportProgress = ModpackInstallProgress(stage: .extractingArchive, fractionCompleted: 0.05)
        defer {
            isImportingModpack = false
            archiveImportProgress = nil
        }

        do {
            let imported = try await modpackCoordinator.importModpack(from: url, nameOverride: nameOverride) { [weak self] update in
                Task { @MainActor in
                    self?.archiveImportProgress = update
                }
            }
            instances = try await instanceCoordinator.listInstances()
            selectedInstanceID = imported.id
            errorMessage = nil
            statusMessage = "Imported \"\(imported.name)\" (Minecraft \(imported.gameVersion))."
            return imported
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func handleDroppedArchiveURLs(_ urls: [URL]) async {
        let supported = urls.filter { url in
            let ext = url.pathExtension.lowercased()
            return ext == "mrpack" || ext == "zip"
        }
        guard !supported.isEmpty else {
            errorMessage = "Drop a .mrpack, CurseForge .zip, Prism/MultiMC .zip, or .blocksmith.zip archive."
            return
        }

        var importedCount = 0
        for url in supported {
            if await importArchiveOrModpack(from: url) != nil {
                importedCount += 1
            }
        }
        if importedCount > 1 {
            statusMessage = "Imported \(importedCount) modpack archives."
        }
    }

    func searchModpacks() async {
        guard let modpackCoordinator else {
            errorMessage = "Modpack catalog coordinator is not configured."
            return
        }
        isSearchingModpacks = true
        defer { isSearchingModpacks = false }
        errorMessage = nil

        do {
            modpackSearchResults = try await modpackCoordinator.search(
                query: modpackSearchQuery,
                provider: modpackSearchProvider
            )
        } catch {
            modpackSearchResults = []
            errorMessage = error.localizedDescription
        }
    }

    func installModpack(_ modpack: Modpack) async -> Bool {
        guard let modpackCoordinator else {
            errorMessage = "Modpack catalog coordinator is not configured."
            return false
        }
        let modpackID = modpack.id
        guard !installingModpackIDs.contains(modpackID) else {
            return false
        }

        installingModpackIDs.insert(modpackID)
        modpackInstallProgress[modpackID] = ModpackInstallProgress(stage: .resolvingVersion, fractionCompleted: 0.02)
        defer {
            installingModpackIDs.remove(modpackID)
            modpackInstallProgress.removeValue(forKey: modpackID)
        }
        errorMessage = nil
        statusMessage = nil

        do {
            let imported = try await modpackCoordinator.installModpack(modpack, version: nil, nameOverride: nil) { [weak self] update in
                Task { @MainActor in
                    self?.modpackInstallProgress[modpackID] = update
                }
            }
            instances = try await instanceCoordinator.listInstances()
            selectedInstanceID = imported.id
            statusMessage = "Installed modpack \"\(imported.name)\" (Minecraft \(imported.gameVersion))."
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func checkModpackUpdate(for instance: MinecraftInstance) async {
        guard let modpackCoordinator else { return }
        checkingUpdateInstanceID = instance.id
        defer { checkingUpdateInstanceID = nil }
        errorMessage = nil

        do {
            if let update = try await modpackCoordinator.checkForUpdate(for: instance) {
                availableModpackUpdates[instance.id] = update
                statusMessage = "Update \(update.versionNumber) is available for \"\(instance.name)\"."
            } else {
                availableModpackUpdates.removeValue(forKey: instance.id)
                statusMessage = "\"\(instance.name)\" is already on the latest modpack version."
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func applyModpackUpdate(for instance: MinecraftInstance) async -> Bool {
        guard let modpackCoordinator, let targetVersion = availableModpackUpdates[instance.id] else {
            return false
        }
        updatingModpackInstanceID = instance.id
        defer { updatingModpackInstanceID = nil }
        errorMessage = nil

        do {
            let updated = try await modpackCoordinator.updateModpack(for: instance.id, to: targetVersion)
            availableModpackUpdates.removeValue(forKey: instance.id)
            instances = try await instanceCoordinator.listInstances()
            selectedInstanceID = updated.id
            statusMessage = "Updated modpack \"\(updated.name)\" to \(targetVersion.versionNumber)."
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func exportInstanceAsMrpack(_ instance: MinecraftInstance, to destinationURL: URL) async -> Bool {
        guard let modpackCoordinator else {
            errorMessage = "Modpack export coordinator is not configured."
            return false
        }
        errorMessage = nil

        do {
            let exportedURL = try await modpackCoordinator.exportModpack(
                instanceID: instance.id,
                to: destinationURL,
                format: .modrinthMrpack
            )
            statusMessage = "Exported \"\(instance.name)\" as \(exportedURL.lastPathComponent)."
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func sanitizedFileStem(from rawName: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let sanitized = rawName
            .components(separatedBy: allowed.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
        return sanitized.isEmpty ? "instance" : sanitized
    }

    func updateInstance(_ instance: MinecraftInstance) async -> Bool {
        do {
            let updated = try await instanceCoordinator.updateInstance(instance)
            instances = try await instanceCoordinator.listInstances()
            selectedInstanceID = updated.id
            errorMessage = nil
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func deleteInstance(_ instance: MinecraftInstance) async {
        do {
            try await instanceCoordinator.deleteInstance(id: instance.id)
            instances.removeAll { $0.id == instance.id }
            if selectedInstanceID == instance.id {
                selectedInstanceID = nil
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func gameDirectoryURL(for instance: MinecraftInstance) -> URL {
        instanceCoordinator.gameDirectoryURL(for: instance)
    }

    func openGameFolder(for instance: MinecraftInstance) {
        do {
            try fileOpener?.openDirectory(at: gameDirectoryURL(for: instance))
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func makeEditorViewModel(for instance: MinecraftInstance) -> InstanceEditorViewModel {
        InstanceEditorViewModel(
            instance: instance,
            instanceCoordinator: instanceCoordinator,
            launchCoordinator: launchCoordinator,
            modLoaderCoordinator: modLoaderCoordinator,
            modCoordinator: modCoordinator,
            fileOpener: fileOpener,
            onSaved: { [weak self] in
                await self?.loadInstances()
            }
        )
    }

    func refreshRunningInstances() async {
        guard let launchCoordinator else {
            runningInstanceIDs = []
            return
        }
        let running = await launchCoordinator.runningInstances()
        runningInstanceIDs = Set(running.map(\.instanceID))
    }

    func launchInstance(_ instance: MinecraftInstance) async -> AsyncStream<ProcessEvent>? {
        guard let launchCoordinator else {
            requestLaunch(instance)
            return nil
        }

        do {
            let stream = try await launchCoordinator.launch(instanceID: instance.id)
            runningInstanceIDs.insert(instance.id)
            instances = try await instanceCoordinator.listInstances()
            errorMessage = nil
            return stream
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func requestLaunch(_ instance: MinecraftInstance) {
        launchNoticeMessage = "Launching \"\(instance.name)\" requires a configured launch coordinator."
    }

    private func sortInstances(_ list: [MinecraftInstance]) -> [MinecraftInstance] {
        switch sortOrder {
        case .recent:
            return list
        case .name:
            return list.sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
        case .version:
            return list.sorted { lhs, rhs in
                let comparison = rhs.gameVersion.localizedStandardCompare(lhs.gameVersion)
                if comparison != .orderedSame {
                    return comparison == .orderedAscending
                }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
        }
    }
}
