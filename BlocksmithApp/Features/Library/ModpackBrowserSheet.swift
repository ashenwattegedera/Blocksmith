import SwiftUI
import BlocksmithDomain

/// Native macOS sheet for browsing and installing remote Modrinth and CurseForge modpacks,
/// or launching local `.mrpack`/`.zip`/Prism archive import.
struct ModpackBrowserSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var viewModel: LibraryViewModel

    private var remoteProviders: [ModpackProviderType] {
        ModpackProviderType.allCases.filter(\.supportsRemoteCatalog)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                headerControls
                Divider()
                contentBody
            }
            .frame(minWidth: 680, minHeight: 480)
            .navigationTitle("Browse Modpacks")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        dismiss()
                        viewModel.isPresentingImportPicker = true
                    } label: {
                        Label("Import Archive…", systemImage: "square.and.arrow.down")
                    }
                }
            }
            .task {
                if viewModel.modpackSearchResults.isEmpty && viewModel.isModpackProviderConfigured(viewModel.modpackSearchProvider) {
                    await viewModel.searchModpacks()
                }
            }
        }
    }

    private var headerControls: some View {
        VStack(alignment: .leading, spacing: BlocksmithSpacing.sm) {
            HStack(spacing: BlocksmithSpacing.md) {
                Picker("Provider", selection: $viewModel.modpackSearchProvider) {
                    ForEach(remoteProviders) { provider in
                        Text(provider.displayName).tag(provider)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 260)
                .onChange(of: viewModel.modpackSearchProvider) { _, _ in
                    Task { await viewModel.searchModpacks() }
                }

                TextField("Search modpacks (e.g. Fabulously Optimized, Cobblemon)", text: $viewModel.modpackSearchQuery)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        Task { await viewModel.searchModpacks() }
                    }

                Button("Search") {
                    Task { await viewModel.searchModpacks() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isSearchingModpacks)
            }

            if viewModel.modpackSearchProvider == .curseforge && !viewModel.isModpackProviderConfigured(.curseforge) {
                HStack(spacing: BlocksmithSpacing.sm) {
                    Image(systemName: "key.fill")
                        .foregroundStyle(.orange)
                    Text("CurseForge search requires BLOCKSMITH_CURSEFORGE_API_KEY in the environment or BlocksmithCurseForgeAPIKey in Info.plist.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(BlocksmithSpacing.lg)
    }

    @ViewBuilder
    private var contentBody: some View {
        if viewModel.isSearchingModpacks {
            ProgressView("Searching \(viewModel.modpackSearchProvider.displayName) modpacks…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if viewModel.modpackSearchResults.isEmpty {
            ContentUnavailableView(
                "No Modpacks Found",
                systemImage: "shippingbox",
                description: Text("Try a different search term or import a .mrpack, CurseForge .zip, or Prism archive locally.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List(viewModel.modpackSearchResults) { pack in
                HStack(alignment: .center, spacing: BlocksmithSpacing.md) {
                    Image(systemName: "shippingbox.fill")
                        .font(.title2)
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 40, height: 40)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: BlocksmithRadius.sm))

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: BlocksmithSpacing.sm) {
                            Text(pack.title)
                                .font(.headline)
                                .lineLimit(1)
                            StatusBadge(text: "by \(pack.author)", tint: .secondary)
                        }

                        if !pack.summary.isEmpty {
                            Text(pack.summary)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }

                        Text("\(pack.downloadCount.formatted()) downloads · \(pack.provider.displayName)")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }

                    Spacer()

                    let isInstalling = viewModel.installingModpackIDs.contains(pack.id)
                    if isInstalling {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Button("Install") {
                            Task {
                                let installed = await viewModel.installModpack(pack)
                                if installed {
                                    dismiss()
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
                .padding(.vertical, BlocksmithSpacing.xs)
            }
            .listStyle(.inset)
        }
    }
}
