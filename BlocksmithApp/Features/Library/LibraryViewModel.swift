import Foundation
import Observation
import BlocksmithDomain
import BlocksmithApplication

/// Presentation state and intents for the Library screen.
@MainActor
@Observable
final class LibraryViewModel {
    private(set) var instances: [MinecraftInstance] = []
    private(set) var isLoading = false
    var searchText = ""
    var errorMessage: String?
    var instancePendingDeletion: MinecraftInstance?
    var isPresentingNewInstanceSheet = false

    private let instanceCoordinator: InstanceCoordinating

    init(instanceCoordinator: InstanceCoordinating) {
        self.instanceCoordinator = instanceCoordinator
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
        case .downloads, .accounts, .mods:
            []
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            return categoryFiltered
        }

        return categoryFiltered.filter { instance in
            instance.name.localizedCaseInsensitiveContains(query)
                || instance.gameVersion.localizedCaseInsensitiveContains(query)
                || (instance.loader?.type.displayName.localizedCaseInsensitiveContains(query) == true)
        }
    }

    func loadInstances() async {
        isLoading = true
        defer { isLoading = false }
        do {
            instances = try await instanceCoordinator.listInstances()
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
            _ = try await instanceCoordinator.createInstance(
                CreateInstanceRequest(
                    name: name,
                    gameVersion: gameVersion,
                    loader: loader,
                    iconName: loader?.isModded == true ? "puzzlepiece.extension.fill" : "cube.fill"
                )
            )
            instances = try await instanceCoordinator.listInstances()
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
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
