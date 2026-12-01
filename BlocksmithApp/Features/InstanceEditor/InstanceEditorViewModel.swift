import Foundation
import Observation
import BlocksmithDomain
import BlocksmithApplication

/// Tab identifiers for the `InstanceEditorView` inspector.
enum InstanceEditorTab: String, CaseIterable, Sendable, Identifiable {
    case general
    case java
    case memory
    case arguments
    case directory

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .java: "Java"
        case .memory: "Memory"
        case .arguments: "Arguments"
        case .directory: "Directory"
        }
    }

    var systemImage: String {
        switch self {
        case .general: "info.circle"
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
    var errorMessage: String?

    private let instanceCoordinator: InstanceCoordinating
    private let launchCoordinator: LaunchCoordinating?
    private let modLoaderCoordinator: ModLoaderCoordinating?
    private let onSaved: @MainActor () async -> Void

    init(
        instance: MinecraftInstance,
        instanceCoordinator: InstanceCoordinating,
        launchCoordinator: LaunchCoordinating? = nil,
        modLoaderCoordinator: ModLoaderCoordinating? = nil,
        onSaved: @escaping @MainActor () async -> Void = {}
    ) {
        self.originalInstance = instance
        self.instanceCoordinator = instanceCoordinator
        self.launchCoordinator = launchCoordinator
        self.modLoaderCoordinator = modLoaderCoordinator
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

    private static func parseArgumentLines(_ text: String) -> [String] {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
