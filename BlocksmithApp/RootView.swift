import SwiftUI

/// Primary `NavigationSplitView` shell for Blocksmith.
struct RootView: View {
    @Bindable var appState: AppState
    @State private var libraryViewModel: LibraryViewModel

    init(dependencies: AppDependencies, appState: AppState) {
        self.appState = appState
        _libraryViewModel = State(initialValue: dependencies.makeLibraryViewModel())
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
    }

    @ViewBuilder
    private func detailContent(for section: SidebarSection) -> some View {
        switch section {
        case .libraryAll, .libraryVanilla, .libraryModded, .libraryModpacks:
            LibraryView(
                section: section,
                viewModel: libraryViewModel
            )
        case .downloads:
            FeaturePlaceholderView(
                title: "Downloads",
                systemImage: "arrow.down.circle",
                description: "Concurrent Minecraft asset, library, and mod downloads will appear here in Milestone 4."
            )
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
