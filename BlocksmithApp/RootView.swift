import SwiftUI
import BlocksmithApplication

/// Primary `NavigationSplitView` shell for Blocksmith.
struct RootView: View {
    @Bindable var appState: AppState
    @Environment(\.controlActiveState) private var controlActiveState
    @State private var libraryViewModel: LibraryViewModel
    @State private var downloadsViewModel: DownloadsViewModel
    @State private var consoleViewModel: ConsoleViewModel
    @State private var accountsViewModel: AccountsViewModel
    @State private var modsViewModel: ModsViewModel
    @State private var isHoveringAccountFooter = false
    private let installationCoordinator: InstallationCoordinating
    private let settingsCoordinator: SettingsCoordinating

    init(dependencies: AppDependencies, appState: AppState) {
        self.appState = appState
        self.installationCoordinator = dependencies.installationCoordinator
        self.settingsCoordinator = dependencies.settingsCoordinator
        _libraryViewModel = State(initialValue: dependencies.makeLibraryViewModel())
        _downloadsViewModel = State(initialValue: dependencies.makeDownloadsViewModel())
        _consoleViewModel = State(initialValue: dependencies.makeConsoleViewModel())
        _accountsViewModel = State(initialValue: dependencies.makeAccountsViewModel())
        _modsViewModel = State(initialValue: dependencies.makeModsViewModel())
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
            .safeAreaInset(edge: .bottom, spacing: 0) {
                sidebarAccountFooter
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 280)
        } detail: {
            detailContent(for: appState.selectedSection ?? .libraryAll)
        }
        .task {
            async let maintenance = installationCoordinator.performStartupMaintenance()
            async let loadAccounts: Void = accountsViewModel.loadAccounts()
            _ = await (maintenance, loadAccounts)
        }
    }

    private var sidebarAccountFooter: some View {
        let isSelected = appState.selectedSection == .accounts
        let isKeySelected = isSelected && controlActiveState == .key

        return VStack(spacing: 0) {
            Divider()
                .opacity(0.45)

            Button {
                appState.selectedSection = .accounts
            } label: {
                HStack(spacing: BlocksmithSpacing.xs) {
                    AccountAvatarView(
                        account: accountsViewModel.activeAccount,
                        size: 28,
                        isHighlighted: isKeySelected
                    )

                    VStack(alignment: .leading, spacing: 1) {
                        if let account = accountsViewModel.activeAccount {
                            Text(account.username)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                                .truncationMode(.tail)

                            if account.isTokenExpired() {
                                Text("Session Expired")
                                    .font(.caption2)
                                    .foregroundStyle(isKeySelected ? Color.white.opacity(0.85) : Color.orange)
                            } else if accountsViewModel.accounts.count > 1 {
                                Text("\(accountsViewModel.accounts.count) accounts")
                                    .font(.caption2)
                                    .foregroundStyle(isKeySelected ? Color.white.opacity(0.75) : Color.secondary)
                            }
                        } else {
                            Text("Sign In")
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 0)
                }
                .foregroundStyle(isKeySelected ? Color.white : Color.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: BlocksmithRadius.sm, style: .continuous)
                        .fill(accountFooterFill(isSelected: isSelected, isKeySelected: isKeySelected))
                )
                .contentShape(RoundedRectangle(cornerRadius: BlocksmithRadius.sm, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { isHoveringAccountFooter = $0 }
            .help("Manage Minecraft accounts (⇧⌘A)")
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
        }
    }

    private func accountFooterFill(isSelected: Bool, isKeySelected: Bool) -> Color {
        if isKeySelected {
            Color.accentColor
        } else if isSelected {
            Color.primary.opacity(0.12)
        } else if isHoveringAccountFooter {
            Color.primary.opacity(0.06)
        } else {
            Color.clear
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
            AccountsView(viewModel: accountsViewModel)
        case .mods:
            ModsView(viewModel: modsViewModel)
        }
    }
}
