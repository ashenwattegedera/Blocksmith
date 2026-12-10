import SwiftUI
import BlocksmithDomain

/// Native macOS view for browsing Modrinth/CurseForge and managing per-instance mods, resource packs, and shaders.
struct ModsView: View {
    @Bindable var viewModel: ModsViewModel

    var body: some View {
        VStack(spacing: 0) {
            controlHeader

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
                .padding(.horizontal, BlocksmithSpacing.lg)
                .padding(.vertical, BlocksmithSpacing.md)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                .labelsHidden()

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
        .onChange(of: viewModel.selectedKind) { _, _ in
            Task { await viewModel.handleSearchScopeChanged() }
        }
        .onChange(of: viewModel.selectedProvider) { _, _ in
            Task { await viewModel.handleSearchScopeChanged() }
        }
    }

    private var controlHeader: some View {
        VStack(spacing: BlocksmithSpacing.sm) {
            HStack(spacing: BlocksmithSpacing.sm) {
                Text("Instance")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize()

                Picker("Instance", selection: instanceBinding) {
                    if viewModel.instances.isEmpty {
                        Text("No Instances").tag(UUID?.none)
                    } else {
                        ForEach(viewModel.instances) { instance in
                            Text(instancePickerLabel(for: instance)).tag(Optional(instance.id))
                        }
                    }
                }
                .labelsHidden()
                .frame(minWidth: 160, idealWidth: 220, maxWidth: 280)

                if let instance = viewModel.selectedInstance {
                    StatusBadge(text: instance.gameVersion, tint: .secondary)
                    StatusBadge(
                        text: instance.loader?.type.displayName ?? "Vanilla",
                        systemImage: instance.isModded ? "puzzlepiece.extension" : "cube",
                        tint: instance.isModded ? .accentColor : .secondary
                    )
                }

                Spacer(minLength: BlocksmithSpacing.sm)

                Picker("Category", selection: $viewModel.selectedKind) {
                    ForEach(ContentKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }

            if viewModel.selectedInstance != nil {
                if viewModel.activeTab == .browse {
                    HStack(spacing: BlocksmithSpacing.sm) {
                        Picker("Source", selection: $viewModel.selectedProvider) {
                            ForEach(ModProviderType.allCases) { provider in
                                Text(provider.displayName).tag(provider)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()

                        searchField(
                            prompt: "Search \(viewModel.selectedKind.displayName.lowercased())...",
                            text: $viewModel.searchQuery,
                            onSubmit: {
                                Task { await viewModel.search() }
                            }
                        )

                        Button("Search") {
                            Task { await viewModel.search() }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(viewModel.isSearching)
                        .fixedSize()
                    }
                } else {
                    HStack(spacing: BlocksmithSpacing.sm) {
                        searchField(
                            prompt: "Filter installed \(viewModel.selectedKind.displayName.lowercased())...",
                            text: $viewModel.installedFilterQuery
                        )

                        Text(installedCountLabel)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize()

                        if !viewModel.installedItems.isEmpty {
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
                            .buttonStyle(.borderedProminent)
                            .disabled(viewModel.isCheckingUpdates)
                            .fixedSize()
                        }
                    }
                }
            }
        }
        .padding(.horizontal, BlocksmithSpacing.lg)
        .padding(.vertical, BlocksmithSpacing.sm)
        .background(.quaternary.opacity(0.35))
        .fixedSize(horizontal: false, vertical: true)
    }

    private func searchField(
        prompt: String,
        text: Binding<String>,
        onSubmit: (() -> Void)? = nil
    ) -> some View {
        HStack(spacing: BlocksmithSpacing.xs) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            TextField(prompt, text: text)
                .textFieldStyle(.plain)
                .onSubmit {
                    onSubmit?()
                }

            if !text.wrappedValue.isEmpty {
                Button {
                    text.wrappedValue = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear")
            }
        }
        .padding(.horizontal, BlocksmithSpacing.xs)
        .frame(height: 28)
        .background(.background, in: RoundedRectangle(cornerRadius: BlocksmithRadius.sm))
        .overlay(
            RoundedRectangle(cornerRadius: BlocksmithRadius.sm)
                .strokeBorder(Color.secondary.opacity(0.28), lineWidth: 1)
        )
    }

    private func instancePickerLabel(for instance: MinecraftInstance) -> String {
        let hasDuplicateName = viewModel.instances.filter { $0.name == instance.name }.count > 1
        return hasDuplicateName ? "\(instance.name) (\(instance.gameVersion))" : instance.name
    }

    private var installedCountLabel: String {
        let isFiltering = !viewModel.installedFilterQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if isFiltering {
            return "\(viewModel.filteredInstalledItems.count) of \(viewModel.installedItems.count)"
        }
        return "\(viewModel.installedItems.count) installed"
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
                modIcon(url: result.iconURL, kind: result.kind)

                VStack(alignment: .leading, spacing: BlocksmithSpacing.xxs) {
                    HStack(spacing: BlocksmithSpacing.xs) {
                        Text(result.title)
                            .font(.headline)
                            .lineLimit(1)

                        Text("by \(result.author)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        if isInstalled {
                            StatusBadge(text: "Installed", systemImage: "checkmark.circle.fill", tint: .green)
                        }
                    }

                    Text(result.summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: BlocksmithSpacing.xs) {
                        Label(
                            "\(result.downloadCount.formatted(.number.notation(.compactName))) downloads",
                            systemImage: "arrow.down.circle"
                        )
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text(result.provider.displayName)

                        if let webURL = result.webURL {
                            Text("·")
                                .foregroundStyle(.tertiary)
                            Link(destination: webURL) {
                                Image(systemName: "arrow.up.right.square")
                            }
                            .help("View on \(result.provider.displayName)")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                installButton(for: result, isInstalled: isInstalled, isInstalling: isInstalling)
            }
        }
    }

    @ViewBuilder
    private func installButton(
        for result: ModSearchResult,
        isInstalled: Bool,
        isInstalling: Bool
    ) -> some View {
        if isInstalled {
            Button {
                Task { _ = await viewModel.install(result) }
            } label: {
                installButtonLabel(isInstalled: true, isInstalling: isInstalling)
            }
            .buttonStyle(.bordered)
            .disabled(isInstalling)
            .fixedSize()
        } else {
            Button {
                Task { _ = await viewModel.install(result) }
            } label: {
                installButtonLabel(isInstalled: false, isInstalling: isInstalling)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isInstalling)
            .fixedSize()
        }
    }

    @ViewBuilder
    private func installButtonLabel(isInstalled: Bool, isInstalling: Bool) -> some View {
        Group {
            if isInstalling {
                ProgressView()
                    .controlSize(.small)
            } else {
                Text(isInstalled ? "Reinstall" : "Install")
            }
        }
        .frame(minWidth: 82)
    }

    private func modIcon(url: URL?, kind: ContentKind) -> some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        fallbackIcon(for: kind)
                    }
                }
            } else {
                fallbackIcon(for: kind)
            }
        }
        .frame(width: 48, height: 48)
        .background(.quaternary.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: BlocksmithRadius.md))
        .overlay(
            RoundedRectangle(cornerRadius: BlocksmithRadius.md)
                .strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1)
        )
    }

    private func fallbackIcon(for kind: ContentKind) -> some View {
        Image(systemName: iconName(for: kind))
            .font(.title2)
            .foregroundStyle(Color.accentColor)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var installedContent: some View {
        if viewModel.isLoadingInstalled {
            ProgressView("Loading \(viewModel.selectedKind.displayName.lowercased())...")
                .frame(maxWidth: .infinity, minHeight: 200)
        } else if viewModel.installedItems.isEmpty {
            ContentUnavailableView {
                Label("No \(viewModel.selectedKind.displayName) Installed", systemImage: iconName(for: viewModel.selectedKind))
            } description: {
                Text("Switch to Browse to search and install verified \(viewModel.selectedKind.displayName.lowercased()).")
            } actions: {
                Button("Browse \(viewModel.selectedKind.displayName)") {
                    viewModel.activeTab = .browse
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, minHeight: 240)
        } else if viewModel.filteredInstalledItems.isEmpty {
            ContentUnavailableView(
                "No Matching \(viewModel.selectedKind.displayName)",
                systemImage: "magnifyingglass",
                description: Text("No installed items match \"\(viewModel.installedFilterQuery)\".")
            )
            .frame(maxWidth: .infinity, minHeight: 240)
        } else {
            LazyVStack(spacing: BlocksmithSpacing.sm) {
                ForEach(viewModel.filteredInstalledItems) { item in
                    installedItemRow(item)
                }
            }
        }
    }

    private func installedItemRow(_ item: InstalledContentItem) -> some View {
        let isUpdating = viewModel.updatingItemID == item.id

        return SurfaceCard {
            HStack(spacing: BlocksmithSpacing.md) {
                Toggle("", isOn: Binding(
                    get: { item.isEnabled },
                    set: { enabled in
                        Task { await viewModel.toggleEnabled(item, enabled: enabled) }
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)

                VStack(alignment: .leading, spacing: BlocksmithSpacing.xxs) {
                    HStack(spacing: BlocksmithSpacing.xs) {
                        Text(item.displayName)
                            .font(.headline)
                            .lineLimit(1)
                            .foregroundStyle(item.isEnabled ? .primary : .secondary)

                        if !item.isEnabled {
                            StatusBadge(text: "Disabled", tint: .secondary)
                        }
                        if let record = item.record {
                            StatusBadge(text: record.versionNumber, tint: .accentColor)
                            StatusBadge(text: record.provider.displayName, tint: .secondary)
                        }
                    }

                    HStack(spacing: BlocksmithSpacing.xs) {
                        Text(item.filename)
                            .font(.caption.monospaced())
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        Text("·")
                            .font(.caption)
                            .foregroundStyle(.tertiary)

                        Text(ByteCountFormatter.string(fromByteCount: item.fileSizeBytes, countStyle: .file))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .fixedSize()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if let update = item.availableUpdate {
                    Button {
                        Task { _ = await viewModel.update(item) }
                    } label: {
                        if isUpdating {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Text("Update to \(update.versionNumber)")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.updatingItemID != nil)
                    .fixedSize()
                }

                Button("Remove", role: .destructive) {
                    Task { await viewModel.remove(item) }
                }
                .buttonStyle(.bordered)
                .fixedSize()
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
