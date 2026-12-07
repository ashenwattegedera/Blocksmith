import SwiftUI
import UniformTypeIdentifiers
import BlocksmithDomain

/// Main Library screen displaying persisted Minecraft instances.
struct LibraryView: View {
    let section: SidebarSection
    @Bindable var viewModel: LibraryViewModel
    var onPlay: ((MinecraftInstance) -> Void)? = nil
    var onInstall: (MinecraftInstance) -> Void = { _ in }

    private var displayedInstances: [MinecraftInstance] {
        viewModel.filteredInstances(for: section)
    }

    var body: some View {
        VStack(spacing: 0) {
            libraryActionBar
            Divider()

            if let statusMessage = viewModel.statusMessage {
                HStack(spacing: BlocksmithSpacing.sm) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text(statusMessage)
                        .font(.subheadline)
                    Spacer()
                    Button("Dismiss") {
                        viewModel.statusMessage = nil
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
                .padding(.horizontal, BlocksmithSpacing.lg)
                .padding(.vertical, BlocksmithSpacing.sm)
                .background(.quaternary.opacity(0.4))
                Divider()
            }

            Group {
                if viewModel.isLoading && viewModel.instances.isEmpty {
                    ProgressView("Loading instances…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if displayedInstances.isEmpty {
                    emptyStateView
                } else {
                    switch viewModel.layoutMode {
                    case .grid:
                        InstanceGrid(
                            instances: displayedInstances,
                            selectedInstanceID: $viewModel.selectedInstanceID,
                            runningInstanceIDs: viewModel.runningInstanceIDs,
                            updateAvailableInstanceIDs: Set(viewModel.availableModpackUpdates.keys),
                            onPlay: { instance in
                                if let onPlay {
                                    onPlay(instance)
                                } else {
                                    viewModel.requestLaunch(instance)
                                }
                            },
                            onInstall: onInstall,
                            onEdit: { viewModel.instanceBeingEdited = $0 },
                            onClone: { instance in
                                Task { _ = await viewModel.cloneInstance(instance) }
                            },
                            onExport: { viewModel.instancePendingExport = $0 },
                            onExportMrpack: { viewModel.instancePendingMrpackExport = $0 },
                            onCheckModpackUpdate: { instance in
                                Task { await viewModel.checkModpackUpdate(for: instance) }
                            },
                            onUpdateModpack: { instance in
                                Task { _ = await viewModel.applyModpackUpdate(for: instance) }
                            },
                            onOpenFolder: { viewModel.openGameFolder(for: $0) },
                            onRequestDelete: { viewModel.instancePendingDeletion = $0 }
                        )
                    case .list:
                        InstanceList(
                            instances: displayedInstances,
                            selectedInstanceID: $viewModel.selectedInstanceID,
                            runningInstanceIDs: viewModel.runningInstanceIDs,
                            updateAvailableInstanceIDs: Set(viewModel.availableModpackUpdates.keys),
                            onPlay: { instance in
                                if let onPlay {
                                    onPlay(instance)
                                } else {
                                    viewModel.requestLaunch(instance)
                                }
                            },
                            onInstall: onInstall,
                            onEdit: { viewModel.instanceBeingEdited = $0 },
                            onClone: { instance in
                                Task { _ = await viewModel.cloneInstance(instance) }
                            },
                            onExport: { viewModel.instancePendingExport = $0 },
                            onExportMrpack: { viewModel.instancePendingMrpackExport = $0 },
                            onCheckModpackUpdate: { instance in
                                Task { await viewModel.checkModpackUpdate(for: instance) }
                            },
                            onUpdateModpack: { instance in
                                Task { _ = await viewModel.applyModpackUpdate(for: instance) }
                            },
                            onOpenFolder: { viewModel.openGameFolder(for: $0) },
                            onRequestDelete: { viewModel.instancePendingDeletion = $0 }
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if viewModel.isDropTargeted {
                    RoundedRectangle(cornerRadius: BlocksmithRadius.lg)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: BlocksmithRadius.lg))
                        .overlay {
                            VStack(spacing: BlocksmithSpacing.sm) {
                                Image(systemName: "shippingbox.and.arrow.backward.fill")
                                    .font(.system(size: 36))
                                    .foregroundStyle(Color.accentColor)
                                Text("Drop Modpack or Instance Archive to Import")
                                    .font(.headline)
                                Text("Supports .mrpack, CurseForge .zip, Prism/MultiMC, and .blocksmith.zip")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(BlocksmithSpacing.lg)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: BlocksmithRadius.md))
                        }
                        .padding(BlocksmithSpacing.md)
                } else if viewModel.isImportingModpack {
                    ZStack {
                        Color.black.opacity(0.25)
                        VStack(spacing: BlocksmithSpacing.sm) {
                            CircularProgressRing(
                                progress: viewModel.archiveImportProgress?.fractionCompleted ?? 0.05,
                                size: 46,
                                lineWidth: 4
                            )
                            Text(importProgressSubtitle)
                                .font(.headline)
                        }
                        .padding(BlocksmithSpacing.xl)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: BlocksmithRadius.lg))
                    }
                }
            }
            .dropDestination(for: URL.self) { items, _ in
                Task { @MainActor in
                    await viewModel.handleDroppedArchiveURLs(items)
                }
                return !items.isEmpty
            } isTargeted: { targeted in
                viewModel.isDropTargeted = targeted
            }
        }
        .navigationTitle(section.title)
        .searchable(text: $viewModel.searchText, prompt: "Filter instances")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Picker("Layout", selection: $viewModel.layoutMode) {
                    ForEach(LibraryLayoutMode.allCases) { mode in
                        Label(mode.title, systemImage: mode.systemImage)
                            .tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .help("Switch between Grid and List layout")

                Menu {
                    Picker("Sort By", selection: $viewModel.sortOrder) {
                        ForEach(LibrarySortOrder.allCases) { order in
                            Text(order.title).tag(order)
                        }
                    }
                } label: {
                    Label("Sort", systemImage: "arrow.up.arrow.down")
                }
                .help("Sort instances")

                Button {
                    if let selected = viewModel.selectedInstance {
                        onInstall(selected)
                    }
                } label: {
                    Label("Install", systemImage: "arrow.down.circle")
                }
                .disabled(viewModel.selectedInstance == nil)
                .keyboardShortcut("i", modifiers: .command)
                .help("Install or verify files for selected instance")

                Button {
                    if let selected = viewModel.selectedInstance {
                        viewModel.instanceBeingEdited = selected
                    }
                } label: {
                    Label("Edit Instance", systemImage: "slider.horizontal.3")
                }
                .disabled(viewModel.selectedInstance == nil)
                .keyboardShortcut("e", modifiers: .command)
                .help("Edit selected instance")

                Button {
                    Task { await viewModel.loadInstances() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .keyboardShortcut("r", modifiers: .command)
                .help("Reload instances from storage")
            }
        }
        .task {
            await viewModel.loadInstances()
        }
        .sheet(isPresented: $viewModel.isPresentingNewInstanceSheet) {
            NewInstanceSheet(
                availableVersions: viewModel.availableVersions,
                isLoadingVersions: viewModel.isLoadingVersions,
                defaultMinimumMemoryMB: viewModel.defaultMinimumMemoryMB,
                defaultMaximumMemoryMB: viewModel.defaultMaximumMemoryMB,
                onRefreshVersions: {
                    await viewModel.loadAvailableVersions(forceRefresh: true)
                },
                onFetchLoaderVersions: { loaderType, gameVersion, forceRefresh in
                    await viewModel.availableLoaderVersions(
                        for: loaderType,
                        minecraftVersion: gameVersion,
                        forceRefresh: forceRefresh
                    )
                },
                onCreate: { request in
                    await viewModel.createInstance(request)
                }
            )
        }
        .sheet(isPresented: $viewModel.isPresentingModpackBrowser) {
            ModpackBrowserSheet(viewModel: viewModel)
        }
        .fileImporter(
            isPresented: $viewModel.isPresentingImportPicker,
            allowedContentTypes: [.zip, UTType(filenameExtension: "mrpack") ?? .data],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task {
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer {
                        if accessed { url.stopAccessingSecurityScopedResource() }
                    }
                    _ = await viewModel.importArchiveOrModpack(from: url)
                }
            case .failure(let error):
                viewModel.errorMessage = error.localizedDescription
            }
        }
        .fileImporter(
            isPresented: Binding(
                get: { viewModel.instancePendingMrpackExport != nil },
                set: { if !$0 { viewModel.instancePendingMrpackExport = nil } }
            ),
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            guard let instance = viewModel.instancePendingMrpackExport else { return }
            viewModel.instancePendingMrpackExport = nil
            switch result {
            case .success(let urls):
                guard let folderURL = urls.first else { return }
                let destinationURL = folderURL.appendingPathComponent(
                    viewModel.suggestedMrpackFileName(for: instance),
                    isDirectory: false
                )
                Task {
                    let accessed = folderURL.startAccessingSecurityScopedResource()
                    defer {
                        if accessed { folderURL.stopAccessingSecurityScopedResource() }
                    }
                    _ = await viewModel.exportInstanceAsMrpack(instance, to: destinationURL)
                }
            case .failure(let error):
                viewModel.errorMessage = error.localizedDescription
            }
        }
        .fileImporter(
            isPresented: Binding(
                get: { viewModel.instancePendingExport != nil },
                set: { if !$0 { viewModel.instancePendingExport = nil } }
            ),
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            guard let instance = viewModel.instancePendingExport else { return }
            viewModel.instancePendingExport = nil
            switch result {
            case .success(let urls):
                guard let folderURL = urls.first else { return }
                let destinationURL = folderURL.appendingPathComponent(
                    viewModel.suggestedExportFileName(for: instance),
                    isDirectory: false
                )
                Task {
                    let accessed = folderURL.startAccessingSecurityScopedResource()
                    defer {
                        if accessed { folderURL.stopAccessingSecurityScopedResource() }
                    }
                    _ = await viewModel.exportInstance(instance, to: destinationURL)
                }
            case .failure(let error):
                viewModel.errorMessage = error.localizedDescription
            }
        }
        .sheet(item: $viewModel.instanceBeingEdited) { instance in
            InstanceEditorView(viewModel: viewModel.makeEditorViewModel(for: instance))
        }
        .confirmationDialog(
            "Delete Instance?",
            isPresented: Binding(
                get: { viewModel.instancePendingDeletion != nil },
                set: { if !$0 { viewModel.instancePendingDeletion = nil } }
            ),
            presenting: viewModel.instancePendingDeletion
        ) { instance in
            Button("Delete \"\(instance.name)\"", role: .destructive) {
                Task {
                    await viewModel.deleteInstance(instance)
                    viewModel.instancePendingDeletion = nil
                }
            }
            Button("Cancel", role: .cancel) {
                viewModel.instancePendingDeletion = nil
            }
        } message: { instance in
            Text("This removes \"\(instance.name)\" and its saves, mods, and configuration from disk.")
        }
        .alert(
            "Instance Error",
            isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                viewModel.errorMessage = nil
            }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .alert(
            "Launch Notice",
            isPresented: Binding(
                get: { viewModel.launchNoticeMessage != nil },
                set: { if !$0 { viewModel.launchNoticeMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                viewModel.launchNoticeMessage = nil
            }
        } message: {
            Text(viewModel.launchNoticeMessage ?? "")
        }
    }

    @ViewBuilder
    private var emptyStateView: some View {
        if !viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ContentUnavailableView.search(text: viewModel.searchText)
        } else if section == .libraryModpacks {
            ContentUnavailableView {
                Label("No Modpacks Yet", systemImage: "shippingbox")
            } description: {
                Text("Browse Modrinth or CurseForge modpacks, or drop a .mrpack, CurseForge, or Prism/MultiMC archive here.")
            } actions: {
                HStack(spacing: BlocksmithSpacing.sm) {
                    Button("Browse Modpacks") {
                        viewModel.isPresentingModpackBrowser = true
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Import Archive…") {
                        viewModel.isPresentingImportPicker = true
                    }
                }
            }
        } else {
            ContentUnavailableView {
                Label("No Instances", systemImage: "cube.transparent")
            } description: {
                Text("Create an independent Minecraft instance or import an existing modpack archive to get started.")
            } actions: {
                HStack(spacing: BlocksmithSpacing.sm) {
                    Button {
                        viewModel.isPresentingNewInstanceSheet = true
                    } label: {
                        Label("New Instance", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        viewModel.isPresentingModpackBrowser = true
                    } label: {
                        Label("Browse Modpacks", systemImage: "shippingbox")
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private var libraryActionBar: some View {
        HStack(spacing: BlocksmithSpacing.sm) {
            Text(libraryCountSummary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize()

            Spacer()

            if section == .libraryModpacks {
                Button {
                    viewModel.isPresentingImportPicker = true
                } label: {
                    Label("Import Archive…", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.bordered)

                Button {
                    viewModel.isPresentingModpackBrowser = true
                } label: {
                    Label("Browse Modpacks", systemImage: "shippingbox.fill")
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button {
                    viewModel.isPresentingModpackBrowser = true
                } label: {
                    Label("Browse Modpacks", systemImage: "shippingbox")
                }
                .buttonStyle(.bordered)

                Button {
                    viewModel.isPresentingImportPicker = true
                } label: {
                    Label("Import…", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.bordered)

                Button {
                    viewModel.isPresentingNewInstanceSheet = true
                } label: {
                    Label("New Instance", systemImage: "plus")
                }
                .keyboardShortcut("n", modifiers: .command)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, BlocksmithSpacing.lg)
        .padding(.vertical, BlocksmithSpacing.sm)
        .background(.quaternary.opacity(0.35))
        .fixedSize(horizontal: false, vertical: true)
    }

    private var libraryCountSummary: String {
        let count = displayedInstances.count
        let isFiltered = !viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let noun = section == .libraryModpacks
            ? (count == 1 ? "modpack" : "modpacks")
            : (count == 1 ? "instance" : "instances")

        if count == 0 {
            return isFiltered ? "No matching \(noun)" : "No \(noun)"
        }
        return isFiltered ? "\(count) matching \(noun)" : "\(count) \(noun)"
    }

    private var importProgressSubtitle: String {
        guard let progress = viewModel.archiveImportProgress else {
            return "Importing modpack archive…"
        }
        if progress.stage == .downloadingFiles && progress.totalFiles > 0 {
            return "Downloading files (\(progress.completedFiles)/\(progress.totalFiles))…"
        }
        return "\(progress.stage.displayTitle)…"
    }
}
