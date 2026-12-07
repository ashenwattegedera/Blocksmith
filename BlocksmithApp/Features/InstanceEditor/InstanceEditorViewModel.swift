import Foundation
import Observation
import BlocksmithDomain
import BlocksmithApplication

/// Tab identifiers for the `InstanceEditorView` inspector.
enum InstanceEditorTab: String, CaseIterable, Sendable, Identifiable {
    case general
    case content
    case java
    case memory
    case arguments
    case directory

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .content: "Content"
        case .java: "Java"
        case .memory: "Memory"
        case .arguments: "Arguments"
        case .directory: "Directory"
        }
    }

    var systemImage: String {
        switch self {
        case .general: "info.circle"
        case .content: "puzzlepiece.extension"
        case .java: "cup.and.saucer"
        case .memory: "memorychip"
        case .arguments: "terminal"
        case .directory: "folder"
        }
    }
}

/// Editable draft state and validation/save logic for a `MinecraftInstance`.
@MainActor
@Observable
final class InstanceEditorViewModel {
    let originalInstance: MinecraftInstance
    let resolvedGameDirectoryURL: URL

    var selectedTab: InstanceEditorTab = .general
    var name: String
    var gameVersion: String
    var loaderType: LoaderConfiguration.LoaderType
    var loaderVersion: String
    var javaPathString: String
    var minimumMemoryMB: Int
    var maximumMemoryMB: Int
    var jvmArgumentsText: String
    var gameArgumentsText: String
    var relativeGameDirectory: String
    var iconName: String?

    private(set) var isSaving = false
    private(set) var discoveredJavaRuntimes: [JavaRuntime] = []
    private(set) var isDetectingJava = false
    private(set) var javaDetectionNote: String?
    private(set) var availableLoaderVersions: [LoaderVersion] = []
    private(set) var isLoadingLoaderVersions = false
    private(set) var loaderVersionNote: String?
    var selectedContentKind: ContentKind = .mod
    private(set) var installedContent: [InstalledContentItem] = []
    private(set) var isLoadingContent = false
    private(set) var isCheckingContentUpdates = false
    var contentStatusMessage: String?
    var errorMessage: String?

    private let instanceCoordinator: InstanceCoordinating
    private let launchCoordinator: LaunchCoordinating?
    private let modLoaderCoordinator: ModLoaderCoordinating?
    private let modCoordinator: ModCoordinating?
    private let fileOpener: (any FileSystemOpening)?
    private let onSaved: @MainActor () async -> Void

    init(
        instance: MinecraftInstance,
        instanceCoordinator: InstanceCoordinating,
        launchCoordinator: LaunchCoordinating? = nil,
        modLoaderCoordinator: ModLoaderCoordinating? = nil,
        modCoordinator: ModCoordinating? = nil,
        fileOpener: (any FileSystemOpening)? = nil,
        onSaved: @escaping @MainActor () async -> Void = {}
    ) {
        self.originalInstance = instance
        self.instanceCoordinator = instanceCoordinator
        self.launchCoordinator = launchCoordinator
        self.modLoaderCoordinator = modLoaderCoordinator
        self.modCoordinator = modCoordinator
        self.fileOpener = fileOpener
        self.resolvedGameDirectoryURL = instanceCoordinator.gameDirectoryURL(for: instance)
        self.onSaved = onSaved

        self.name = instance.name
        self.gameVersion = instance.gameVersion
        self.loaderType = instance.loader?.type ?? .vanilla
        self.loaderVersion = instance.loader?.version ?? ""
        self.javaPathString = instance.javaPath?.path ?? ""
        self.minimumMemoryMB = instance.minimumMemoryMB
        self.maximumMemoryMB = instance.maximumMemoryMB
        self.jvmArgumentsText = instance.jvmArguments.joined(separator: "\n")
        self.gameArgumentsText = instance.gameArguments.joined(separator: "\n")
        self.relativeGameDirectory = instance.relativeGameDirectory
        self.iconName = instance.iconName
    }

    var displayIconName: String {
        iconName ?? (loaderType.isModded ? "puzzlepiece.extension.fill" : "cube.fill")
    }

    var memoryRangeIsValid: Bool {
        minimumMemoryMB >= 128 && minimumMemoryMB <= maximumMemoryMB
    }

    var hasUnsavedChanges: Bool {
        buildUpdatedInstance() != originalInstance
    }

    func openGameDirectory() {
        do {
            try fileOpener?.openDirectory(at: resolvedGameDirectoryURL)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    var hasLoaderOrVersionChanges: Bool {
        let updated = buildUpdatedInstance()
        return updated.gameVersion != originalInstance.gameVersion
            || updated.loader != originalInstance.loader
    }

    func buildUpdatedInstance() -> MinecraftInstance {
        let trimmedJavaPath = javaPathString.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedJavaURL = trimmedJavaPath.isEmpty ? nil : URL(fileURLWithPath: trimmedJavaPath)

        let resolvedLoader: LoaderConfiguration? = if loaderType == .vanilla {
            nil
        } else {
            LoaderConfiguration(
                type: loaderType,
                version: loaderVersion.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }

        let trimmedIcon = iconName?.trimmingCharacters(in: .whitespacesAndNewlines)

        var updated = originalInstance
        updated.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.gameVersion = gameVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.loader = resolvedLoader
        updated.javaPath = resolvedJavaURL
        updated.minimumMemoryMB = minimumMemoryMB
        updated.maximumMemoryMB = maximumMemoryMB
        updated.jvmArguments = Self.parseArgumentLines(jvmArgumentsText)
        updated.gameArguments = Self.parseArgumentLines(gameArgumentsText)
        updated.relativeGameDirectory = relativeGameDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.iconName = (trimmedIcon?.isEmpty == false) ? trimmedIcon : nil
        return updated
    }

    func applyMemoryPreset(minimumMB: Int, maximumMB: Int) {
        minimumMemoryMB = minimumMB
        maximumMemoryMB = maximumMB
    }

    func resetChanges() {
        name = originalInstance.name
        gameVersion = originalInstance.gameVersion
        loaderType = originalInstance.loader?.type ?? .vanilla
        loaderVersion = originalInstance.loader?.version ?? ""
        javaPathString = originalInstance.javaPath?.path ?? ""
        minimumMemoryMB = originalInstance.minimumMemoryMB
        maximumMemoryMB = originalInstance.maximumMemoryMB
        jvmArgumentsText = originalInstance.jvmArguments.joined(separator: "\n")
        gameArgumentsText = originalInstance.gameArguments.joined(separator: "\n")
        relativeGameDirectory = originalInstance.relativeGameDirectory
        iconName = originalInstance.iconName
        errorMessage = nil
    }

    func save() async -> Bool {
        isSaving = true
        defer { isSaving = false }
        do {
            let updated = buildUpdatedInstance()
            _ = try await instanceCoordinator.updateInstance(updated)
            errorMessage = nil
            await onSaved()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func detectJavaRuntimes() async {
        guard let launchCoordinator else {
            javaDetectionNote = "Java detection is unavailable."
            return
        }
        isDetectingJava = true
        defer { isDetectingJava = false }
        do {
            let runtimes = try await launchCoordinator.discoverJavaRuntimes()
            discoveredJavaRuntimes = runtimes
            javaDetectionNote = runtimes.isEmpty
                ? "No registered system JDKs found via `/usr/libexec/java_home -V`."
                : "Found \(runtimes.count) installed Java runtime(s)."
        } catch {
            javaDetectionNote = error.localizedDescription
        }
    }

    func loadAvailableLoaderVersions(forceRefresh: Bool = false) async {
        guard loaderType.isModded else {
            availableLoaderVersions = []
            loaderVersionNote = nil
            return
        }

        guard let modLoaderCoordinator else {
            loaderVersionNote = "Loader metadata service is unavailable."
            return
        }

        isLoadingLoaderVersions = true
        defer { isLoadingLoaderVersions = false }

        do {
            let versions = try await modLoaderCoordinator.availableVersions(
                for: loaderType,
                minecraftVersion: gameVersion,
                forceRefresh: forceRefresh
            )
            availableLoaderVersions = versions
            if versions.isEmpty {
                loaderVersionNote = "No \(loaderType.displayName) builds listed for Minecraft \(gameVersion)."
            } else {
                loaderVersionNote = "Found \(versions.count) \(loaderType.displayName) build(s) for \(gameVersion)."
                let trimmed = loaderVersion.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty || !versions.contains(where: { $0.version == trimmed }) {
                    loaderVersion = versions.first(where: \.isRecommended)?.version
                        ?? versions.first?.version
                        ?? loaderVersion
                }
            }
        } catch {
            availableLoaderVersions = []
            loaderVersionNote = error.localizedDescription
        }
    }

    func loadInstalledContent() async {
        guard let modCoordinator else {
            installedContent = []
            return
        }
        isLoadingContent = true
        defer { isLoadingContent = false }

        do {
            installedContent = try await modCoordinator.listInstalledContent(
                for: originalInstance,
                kind: selectedContentKind
            )
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func toggleContent(_ item: InstalledContentItem, enabled: Bool) async {
        guard let modCoordinator else { return }
        do {
            let updated = try await modCoordinator.toggleEnabled(item, enabled: enabled, in: originalInstance)
            if let index = installedContent.firstIndex(where: { $0.id == item.id }) {
                installedContent[index] = updated
            }
            contentStatusMessage = "\(enabled ? "Enabled" : "Disabled") \(updated.displayName)."
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func removeContent(_ item: InstalledContentItem) async {
        guard let modCoordinator else { return }
        do {
            try await modCoordinator.remove(item, from: originalInstance)
            installedContent.removeAll { $0.id == item.id }
            contentStatusMessage = "Removed \(item.displayName)."
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func checkForContentUpdates() async {
        guard let modCoordinator else { return }
        isCheckingContentUpdates = true
        defer { isCheckingContentUpdates = false }
        do {
            let updated = try await modCoordinator.checkForUpdates(
                for: originalInstance,
                kind: selectedContentKind
            )
            installedContent = updated
            let count = updated.filter { $0.availableUpdate != nil }.count
            contentStatusMessage = count == 0
                ? "All \(selectedContentKind.displayName.lowercased()) are up to date."
                : "Found \(count) update(s)."
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func updateContent(_ item: InstalledContentItem) async {
        guard let modCoordinator, let version = item.availableUpdate else { return }
        do {
            let updated = try await modCoordinator.update(item, to: version, in: originalInstance)
            if let index = installedContent.firstIndex(where: { $0.id == item.id }) {
                installedContent[index] = updated
            }
            contentStatusMessage = "Updated \(updated.displayName) to \(version.versionNumber)."
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private static func parseArgumentLines(_ text: String) -> [String] {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
