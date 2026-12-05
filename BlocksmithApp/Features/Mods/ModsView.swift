import SwiftUI
import BlocksmithDomain

/// Native macOS view for browsing Modrinth/CurseForge and managing per-instance mods, resource packs, and shaders.
struct ModsView: View {
    @Bindable var viewModel: ModsViewModel

    var body: some View {
        VStack(spacing: 0) {
            filterHeader

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: BlocksmithSpacing.md) {
                    if let errorMessage = viewModel.errorMessage {
                        messageBanner(text: errorMessage, systemImage: "exclamationmark.triangle.fill", tint: .orange) {
                            viewModel.errorMessage = nil
                        }
                    }

                    if let statusMessage = viewModel.statusMessage {
                        messageBanner(text: statusMessage, systemImage: "checkmark.circle.fill", tint: .green) {
                            viewModel.statusMessage = nil
                        }
                    }

                    if viewModel.selectedInstance == nil {
                        ContentUnavailableView(
                            "No Instances Available",
                            systemImage: "square.stack.3d.up",
                            description: Text("Create a Minecraft instance in the Library to install mods, resource packs, and shaders.")
                        )
                        .frame(maxWidth: .infinity, minHeight: 280)
                    } else if viewModel.activeTab == .browse {
                        browseContent
                    } else {
                        installedContent
                    }
                }
                .padding(BlocksmithSpacing.lg)
            }
        }
        .navigationTitle("Mods & Content")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Picker("Mode", selection: $viewModel.activeTab) {
                    ForEach(ModsViewModel.Tab.allCases) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                .pickerStyle(.segmented)

                if viewModel.activeTab == .installed {
                    Button {
                        Task { await viewModel.checkForUpdates() }
                    } label: {
                        if viewModel.isCheckingUpdates {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Label("Check Updates", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    .disabled(viewModel.selectedInstance == nil || viewModel.isCheckingUpdates)
                }

                Button {
                    Task {
                        if viewModel.activeTab == .browse {
                            await viewModel.search()
                        } else {
                            await viewModel.loadInstalledContent()
                        }
                    }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(viewModel.selectedInstance == nil)
            }
        }
        .task {
            await viewModel.loadInstances()
        }
        .task(id: "\(viewModel.selectedInstanceID?.uuidString ?? "none")-\(viewModel.selectedKind.rawValue)") {
            await viewModel.loadInstalledContent()
        }
    }

    private var filterHeader: some View {
        HStack(spacing: BlocksmithSpacing.md) {
            Picker("Instance", selection: instanceBinding) {
                if viewModel.instances.isEmpty {
                    Text("No Instances").tag(UUID?.none)
                } else {
                    ForEach(viewModel.instances) { instance in
                        Text("\(instance.name) (\(instance.gameVersion))").tag(Optional(instance.id))
                    }
                }
            }
            .frame(maxWidth: 260)

            if let instance = viewModel.selectedInstance {
                StatusBadge(text: instance.gameVersion, tint: .secondary)
                StatusBadge(
                    text: instance.loader?.type.displayName ?? "Vanilla",
                    systemImage: instance.isModded ? "puzzlepiece.extension" : "cube",
                    tint: instance.isModded ? .accentColor : .secondary
                )
            }

            Spacer()

            Picker("Category", selection: $viewModel.selectedKind) {
                ForEach(ContentKind.allCases) { kind in
                    Text(kind.displayName).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 320)
        }
        .padding(.horizontal, BlocksmithSpacing.lg)
        .padding(.vertical, BlocksmithSpacing.sm)
        .background(.bar)
    }

    private var instanceBinding: Binding<UUID?> {
        Binding(
            get: { viewModel.selectedInstanceID },
            set: { newID in
                Task { await viewModel.selectInstance(newID) }
            }
        )
    }

    @ViewBuilder
    private var browseContent: some View {
        HStack(spacing: BlocksmithSpacing.sm) {
            Picker("Source", selection: $viewModel.selectedProvider) {
                ForEach(ModProviderType.allCases) { provider in
                    Text(provider.displayName).tag(provider)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 220)

            TextField(
                "Search \(viewModel.selectedKind.displayName.lowercased())...",
                text: $viewModel.searchQuery
            )
            .textFieldStyle(.roundedBorder)
            .onSubmit {
                Task { await viewModel.search() }
            }

            Button("Search") {
                Task { await viewModel.search() }
            }
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.isSearching)
        }

        if viewModel.selectedProvider == .curseforge && !viewModel.isSelectedProviderConfigured {
            SurfaceCard {
                HStack(spacing: BlocksmithSpacing.sm) {
                    Image(systemName: "key.fill")
                        .foregroundStyle(.orange)
                    Text("CurseForge requires an API key. Set BLOCKSMITH_CURSEFORGE_API_KEY in your environment or BlocksmithCurseForgeAPIKey in Info.plist.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
        }

        if viewModel.isSearching {
            ProgressView("Searching \(viewModel.selectedProvider.displayName)...")
                .frame(maxWidth: .infinity, minHeight: 200)
        } else if viewModel.searchResults.isEmpty {
            ContentUnavailableView(
                "Search \(viewModel.selectedProvider.displayName)",
                systemImage: "magnifyingglass",
                description: Text("Results are filtered automatically for Minecraft \(viewModel.selectedInstance?.gameVersion ?? "")\(viewModel.selectedKind == .mod ? " (\(viewModel.selectedInstance?.loader?.type.displayName ?? "Vanilla"))" : "").")
            )
            .frame(maxWidth: .infinity, minHeight: 240)
        } else {
            LazyVStack(spacing: BlocksmithSpacing.sm) {
                ForEach(viewModel.searchResults) { result in
                    searchResultRow(result)
                }
            }
        }
    }

    private func searchResultRow(_ result: ModSearchResult) -> some View {
        let isInstalling = viewModel.installingProjectIDs.contains(result.projectID)
        let isInstalled = viewModel.installedProjectIDs.contains(result.projectID)

        return SurfaceCard {
            HStack(alignment: .center, spacing: BlocksmithSpacing.md) {
                Image(systemName: iconName(for: result.kind))
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 40, height: 40)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: BlocksmithRadius.sm))

                VStack(alignment: .leading, spacing: BlocksmithSpacing.xxs) {
                    HStack(spacing: BlocksmithSpacing.xs) {
                        Text(result.title)
                            .font(.headline)
                        StatusBadge(text: "by \(result.author)", tint: .secondary)
                        StatusBadge(
                            text: "\(result.downloadCount.formatted()) downloads",
                            systemImage: "arrow.down.circle",
                            tint: .secondary
                        )
                    }

                    Text(result.summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Spacer()

                if isInstalled {
                    StatusBadge(text: "Installed", systemImage: "checkmark.circle.fill", tint: .green)
                }

                Button {
                    Task { _ = await viewModel.install(result) }
                } label: {
                    if isInstalling {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text(isInstalled ? "Reinstall" : "Install")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isInstalling)
            }
        }
    }

    @ViewBuilder
    private var installedContent: some View {
        if viewModel.isLoadingInstalled {
            ProgressView("Loading \(viewModel.selectedKind.displayName.lowercased())...")
                .frame(maxWidth: .infinity, minHeight: 200)
        } else if viewModel.installedItems.isEmpty {
            ContentUnavailableView(
                "No \(viewModel.selectedKind.displayName) Installed",
                systemImage: iconName(for: viewModel.selectedKind),
                description: Text("Switch to Browse to search and install verified \(viewModel.selectedKind.displayName.lowercased()).")
            )
            .frame(maxWidth: .infinity, minHeight: 240)
        } else {
            LazyVStack(spacing: BlocksmithSpacing.sm) {
                ForEach(viewModel.installedItems) { item in
                    installedItemRow(item)
                }
            }
        }
    }

    private func installedItemRow(_ item: InstalledContentItem) -> some View {
        SurfaceCard {
            HStack(spacing: BlocksmithSpacing.md) {
                Toggle("", isOn: Binding(
                    get: { item.isEnabled },
                    set: { enabled in
                        Task { await viewModel.toggleEnabled(item, enabled: enabled) }
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: BlocksmithSpacing.xs) {
                        Text(item.displayName)
                            .font(.headline)
                            .foregroundStyle(item.isEnabled ? .primary : .secondary)

                        if !item.isEnabled {
                            StatusBadge(text: "Disabled", tint: .secondary)
                        }
                        if let record = item.record {
                            StatusBadge(text: record.versionNumber, tint: .accentColor)
                            StatusBadge(text: record.provider.displayName, tint: .secondary)
                        }
                    }

                    Text(item.filename)
                        .font(.caption.monospaced())
                        .foregroundStyle(.tertiary)
                }

                Spacer()

                if let update = item.availableUpdate {
                    Button("Update to \(update.versionNumber)") {
                        Task { _ = await viewModel.update(item) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.updatingItemID != nil)
                }

                Button("Remove", role: .destructive) {
                    Task { await viewModel.remove(item) }
                }
            }
        }
    }

    private func iconName(for kind: ContentKind) -> String {
        switch kind {
        case .mod: "puzzlepiece.extension.fill"
        case .resourcePack: "paintbrush.fill"
        case .shaderPack: "sparkles"
        }
    }

    private func messageBanner(
        text: String,
        systemImage: String,
        tint: Color,
        onDismiss: @escaping () -> Void
    ) -> some View {
        SurfaceCard {
            HStack(spacing: BlocksmithSpacing.xs) {
                Image(systemName: systemImage)
                    .foregroundStyle(tint)
                Text(text)
                    .font(.subheadline)
                Spacer()
                Button("Dismiss", action: onDismiss)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
