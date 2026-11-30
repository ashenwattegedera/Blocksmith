import SwiftUI
import BlocksmithDomain

/// Main Library screen displaying persisted Minecraft instances.
struct LibraryView: View {
    let section: SidebarSection
    @Bindable var viewModel: LibraryViewModel

    private var displayedInstances: [MinecraftInstance] {
        viewModel.filteredInstances(for: section)
    }

    private let columns = [
        GridItem(.adaptive(minimum: 220, maximum: 280), spacing: 16),
    ]

    var body: some View {
        Group {
            if viewModel.isLoading && viewModel.instances.isEmpty {
                ProgressView("Loading instances…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if displayedInstances.isEmpty {
                emptyStateView
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(displayedInstances) { instance in
                            InstanceCard(instance: instance) {
                                viewModel.instancePendingDeletion = instance
                            }
                        }
                    }
                    .padding(20)
                }
            }
        }
        .navigationTitle(section.title)
        .searchable(text: $viewModel.searchText, prompt: "Filter instances")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    Task { await viewModel.loadInstances() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .help("Reload instances from storage")

                Button {
                    viewModel.isPresentingNewInstanceSheet = true
                } label: {
                    Label("New Instance", systemImage: "plus")
                }
                .keyboardShortcut("n", modifiers: .command)
                .help("Create a new Minecraft instance")
            }
        }
        .task {
            await viewModel.loadInstances()
        }
        .sheet(isPresented: $viewModel.isPresentingNewInstanceSheet) {
            NewInstanceSheet { name, version, loader in
                await viewModel.createInstance(name: name, gameVersion: version, loader: loader)
            }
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
    }

    @ViewBuilder
    private var emptyStateView: some View {
        if !viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ContentUnavailableView.search(text: viewModel.searchText)
        } else if section == .libraryModpacks {
            ContentUnavailableView(
                "No Modpacks Yet",
                systemImage: "shippingbox",
                description: Text("Modrinth, CurseForge, and Prism modpack importing arrives in Milestone 10.")
            )
        } else {
            ContentUnavailableView {
                Label("No Instances", systemImage: "cube.transparent")
            } description: {
                Text("Create an independent Minecraft instance to get started.")
            } actions: {
                HStack(spacing: 12) {
                    Button("New Instance") {
                        viewModel.isPresentingNewInstanceSheet = true
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Add Sample Instance") {
                        Task { await viewModel.createSampleInstance() }
                    }
                }
            }
        }
    }
}
