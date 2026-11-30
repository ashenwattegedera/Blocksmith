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
    private(set) var isLoading = false
    var layoutMode: LibraryLayoutMode = .grid
    var sortOrder: LibrarySortOrder = .recent
    var searchText = ""
    var selectedInstanceID: UUID?
    var errorMessage: String?
    var launchNoticeMessage: String?
    var instancePendingDeletion: MinecraftInstance?
    var instanceBeingEdited: MinecraftInstance?
    var isPresentingNewInstanceSheet = false

    private let instanceCoordinator: InstanceCoordinating
    private let launchCoordinator: LaunchCoordinating?

    init(
        instanceCoordinator: InstanceCoordinating,
        launchCoordinator: LaunchCoordinating? = nil
    ) {
        self.instanceCoordinator = instanceCoordinator
        self.launchCoordinator = launchCoordinator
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
            []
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
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func createInstance(
        name: String,
        gameVersion: String,
        loader: LoaderConfiguration? = nil
    ) async -> Bool {
        do {
            let created = try await instanceCoordinator.createInstance(
                CreateInstanceRequest(
                    name: name,
                    gameVersion: gameVersion,
                    loader: loader,
                    iconName: loader?.isModded == true ? "puzzlepiece.extension.fill" : "cube.fill"
                )
            )
            instances = try await instanceCoordinator.listInstances()
            selectedInstanceID = created.id
            errorMessage = nil
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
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

    func createSampleInstance() async {
        let baseName = "Vanilla 1.21.4"
        var candidate = baseName
        var suffix = 2
        while instances.contains(where: { $0.name.compare(candidate, options: .caseInsensitive) == .orderedSame }) {
            candidate = "\(baseName) (\(suffix))"
            suffix += 1
        }
        _ = await createInstance(name: candidate, gameVersion: "1.21.4", loader: nil)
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

    func makeEditorViewModel(for instance: MinecraftInstance) -> InstanceEditorViewModel {
        InstanceEditorViewModel(
            instance: instance,
            instanceCoordinator: instanceCoordinator,
            launchCoordinator: launchCoordinator,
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
