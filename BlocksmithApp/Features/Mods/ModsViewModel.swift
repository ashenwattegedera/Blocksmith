import Foundation
import Observation
import BlocksmithDomain
import BlocksmithApplication

/// Presentation state and intents for browsing, installing, toggling, updating, and removing mods & packs.
@MainActor
@Observable
final class ModsViewModel {
    enum Tab: String, CaseIterable, Sendable, Identifiable {
        case browse
        case installed

        var id: String { rawValue }
        var title: String {
            switch self {
            case .browse: "Browse"
            case .installed: "Installed"
            }
        }
    }

    private(set) var instances: [MinecraftInstance] = []
    var selectedInstanceID: UUID?
    var activeTab: Tab = .browse
    var selectedKind: ContentKind = .mod
    var selectedProvider: ModProviderType = .modrinth
    var searchQuery = ""
    var installedFilterQuery = ""

    private(set) var searchResults: [ModSearchResult] = []
    private(set) var installedItems: [InstalledContentItem] = []
    private(set) var isLoadingInstances = false
    private(set) var isSearching = false
    private(set) var isLoadingInstalled = false
    private(set) var installingProjectIDs: Set<String> = []
    private(set) var isCheckingUpdates = false
    private(set) var updatingItemID: String?
    var errorMessage: String?
    var statusMessage: String?

    private let instanceCoordinator: InstanceCoordinating
    private let modCoordinator: ModCoordinating

    init(
        instanceCoordinator: InstanceCoordinating,
        modCoordinator: ModCoordinating
    ) {
        self.instanceCoordinator = instanceCoordinator
        self.modCoordinator = modCoordinator
    }

    var selectedInstance: MinecraftInstance? {
        guard let selectedInstanceID else { return nil }
        return instances.first { $0.id == selectedInstanceID }
    }

    var isSelectedProviderConfigured: Bool {
        modCoordinator.isProviderConfigured(selectedProvider)
    }

    var installedProjectIDs: Set<String> {
        Set(installedItems.compactMap { $0.record?.projectID })
    }

    var filteredInstalledItems: [InstalledContentItem] {
        let trimmed = installedFilterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return installedItems }
        return installedItems.filter { item in
            item.displayName.localizedCaseInsensitiveContains(trimmed)
                || item.filename.localizedCaseInsensitiveContains(trimmed)
        }
    }

    func loadInstances() async {
        isLoadingInstances = true
        defer { isLoadingInstances = false }

        do {
            let loaded = try await instanceCoordinator.listInstances()
            instances = loaded
            if let selectedInstanceID, loaded.contains(where: { $0.id == selectedInstanceID }) {
                await loadInstalledContent()
            } else {
                self.selectedInstanceID = loaded.first(where: \.isModded)?.id ?? loaded.first?.id
                if self.selectedInstanceID != nil {
                    await loadInstalledContent()
                } else {
                    installedItems = []
                }
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func selectInstance(_ id: UUID?) async {
        selectedInstanceID = id
        searchResults = []
        installedFilterQuery = ""
        await loadInstalledContent()
    }

    func handleSearchScopeChanged() async {
        searchResults = []
        errorMessage = nil

        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard activeTab == .browse,
              selectedInstance != nil,
              isSelectedProviderConfigured,
              !trimmed.isEmpty else {
            return
        }

        await search()
    }

    func loadInstalledContent() async {
        guard let instance = selectedInstance else {
            installedItems = []
            return
        }

        isLoadingInstalled = true
        defer { isLoadingInstalled = false }

        do {
            installedItems = try await modCoordinator.listInstalledContent(for: instance, kind: selectedKind)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func search() async {
        guard let instance = selectedInstance else {
            errorMessage = "Create or select a Minecraft instance first."
            return
        }

        isSearching = true
        defer { isSearching = false }
        errorMessage = nil

        let query = ModSearchQuery(
            query: searchQuery,
            kind: selectedKind,
            provider: selectedProvider,
            gameVersion: instance.gameVersion,
            loader: instance.loader?.type
        )

        do {
            searchResults = try await modCoordinator.search(query)
        } catch {
            searchResults = []
            errorMessage = error.localizedDescription
        }
    }

    func install(_ result: ModSearchResult) async -> Bool {
        guard let instance = selectedInstance else {
            errorMessage = "Select a target instance before installing."
            return false
        }
        guard !installingProjectIDs.contains(result.projectID) else {
            return false
        }

        installingProjectIDs.insert(result.projectID)
        defer { installingProjectIDs.remove(result.projectID) }
        errorMessage = nil
        statusMessage = nil

        do {
            let updated = try await modCoordinator.install(project: result, version: nil, into: instance)
            installedItems = updated
            statusMessage = "Installed \"\(result.title)\" into \(instance.name)."
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func toggleEnabled(_ item: InstalledContentItem, enabled: Bool) async {
        guard let instance = selectedInstance else { return }
        errorMessage = nil

        do {
            let updatedItem = try await modCoordinator.toggleEnabled(item, enabled: enabled, in: instance)
            if let index = installedItems.firstIndex(where: { $0.id == item.id }) {
                installedItems[index] = updatedItem
            } else {
                await loadInstalledContent()
            }
            statusMessage = "\(enabled ? "Enabled" : "Disabled") \(updatedItem.displayName)."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func remove(_ item: InstalledContentItem) async {
        guard let instance = selectedInstance else { return }
        errorMessage = nil

        do {
            try await modCoordinator.remove(item, from: instance)
            installedItems.removeAll { $0.id == item.id }
            statusMessage = "Removed \(item.displayName)."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func checkForUpdates() async {
        guard let instance = selectedInstance else { return }
        isCheckingUpdates = true
        defer { isCheckingUpdates = false }
        errorMessage = nil

        do {
            let checked = try await modCoordinator.checkForUpdates(for: instance, kind: selectedKind)
            installedItems = checked
            let updateCount = checked.filter { $0.availableUpdate != nil }.count
            statusMessage = updateCount == 0
                ? "All \(selectedKind.displayName.lowercased()) are up to date."
                : "Found \(updateCount) update(s) available."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func update(_ item: InstalledContentItem) async -> Bool {
        guard let instance = selectedInstance, let targetVersion = item.availableUpdate else {
            return false
        }
        guard updatingItemID == nil else { return false }

        updatingItemID = item.id
        defer { updatingItemID = nil }
        errorMessage = nil

        do {
            let updated = try await modCoordinator.update(item, to: targetVersion, in: instance)
            if let index = installedItems.firstIndex(where: { $0.id == item.id }) {
                installedItems[index] = updated
            } else {
                await loadInstalledContent()
            }
            statusMessage = "Updated \(updated.displayName) to \(targetVersion.versionNumber)."
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
