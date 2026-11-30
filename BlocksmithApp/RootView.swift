import SwiftUI
import BlocksmithApplication

/// Primary `NavigationSplitView` shell for Blocksmith.
struct RootView: View {
    @Bindable var appState: AppState
    @State private var libraryViewModel: LibraryViewModel
    @State private var downloadsViewModel: DownloadsViewModel
    @State private var consoleViewModel: ConsoleViewModel
    private let installationCoordinator: InstallationCoordinating
    private let settingsCoordinator: SettingsCoordinating

    init(dependencies: AppDependencies, appState: AppState) {
        self.appState = appState
        self.installationCoordinator = dependencies.installationCoordinator
        self.settingsCoordinator = dependencies.settingsCoordinator
        _libraryViewModel = State(initialValue: dependencies.makeLibraryViewModel())
        _downloadsViewModel = State(initialValue: dependencies.makeDownloadsViewModel())
        _consoleViewModel = State(initialValue: dependencies.makeConsoleViewModel())
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $appState.selectedSection) {
                Section("Library") {
                    ForEach(SidebarSection.librarySections) { section in
                        Label(section.title, systemImage: section.systemImage)
                            .tag(section)
                    }
                }

                Section("Workspace") {
                    ForEach(SidebarSection.workspaceSections) { section in
                        Label(section.title, systemImage: section.systemImage)
                            .tag(section)
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 280)
        } detail: {
            detailContent(for: appState.selectedSection ?? .libraryAll)
        }
        .task {
            await installationCoordinator.performStartupMaintenance()
        }
    }

    @ViewBuilder
    private func detailContent(for section: SidebarSection) -> some View {
        switch section {
        case .libraryAll, .libraryVanilla, .libraryModded, .libraryModpacks:
            LibraryView(
                section: section,
                viewModel: libraryViewModel,
                onPlay: { instance in
                    Task {
                        guard let stream = await libraryViewModel.launchInstance(instance) else {
                            return
                        }
                        consoleViewModel.attach(to: stream, instance: instance) {
                            await libraryViewModel.refreshRunningInstances()
                        }
                        if let settings = try? await settingsCoordinator.loadSettings(),
                           settings.showConsoleOnLaunch {
                            appState.selectedSection = .console
                        }
                    }
                },
                onInstall: { instance in
                    downloadsViewModel.startInstallation(for: instance)
                    appState.selectedSection = .downloads
                }
            )
        case .downloads:
            DownloadsView(viewModel: downloadsViewModel)
        case .console:
            ConsoleView(viewModel: consoleViewModel)
        case .accounts:
            FeaturePlaceholderView(
                title: "Accounts",
                systemImage: "person.crop.circle",
                description: "Microsoft OAuth + PKCE sign-in and Keychain-backed account switching arrive in Milestone 7."
            )
        case .mods:
            FeaturePlaceholderView(
                title: "Mods",
                systemImage: "wand.and.stars",
                description: "Modrinth and CurseForge mod management arrives in Milestone 9."
            )
        }
    }
}
