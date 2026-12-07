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
            .frame(minWidth: 720, minHeight: 500)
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
            HStack(spacing: BlocksmithSpacing.sm) {
                Picker("Provider", selection: $viewModel.modpackSearchProvider) {
                    ForEach(remoteProviders) { provider in
                        Text(provider.displayName).tag(provider)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .onChange(of: viewModel.modpackSearchProvider) { _, _ in
                    Task { await viewModel.searchModpacks() }
                }

                HStack(spacing: BlocksmithSpacing.xs) {
                    Image(systemName: "magnifyingglass")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    TextField("Search modpacks (e.g. Fabulously Optimized, Cobblemon)", text: $viewModel.modpackSearchQuery)
                        .textFieldStyle(.plain)
                        .onSubmit {
                            Task { await viewModel.searchModpacks() }
                        }

                    if !viewModel.modpackSearchQuery.isEmpty {
                        Button {
                            viewModel.modpackSearchQuery = ""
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

                Button("Search") {
                    Task { await viewModel.searchModpacks() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isSearchingModpacks)
                .fixedSize()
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
        .padding(.horizontal, BlocksmithSpacing.lg)
        .padding(.vertical, BlocksmithSpacing.sm)
        .background(.quaternary.opacity(0.35))
        .fixedSize(horizontal: false, vertical: true)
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
            ScrollView {
                LazyVStack(spacing: BlocksmithSpacing.sm) {
                    ForEach(viewModel.modpackSearchResults) { pack in
                        modpackRow(pack)
                    }
                }
                .padding(.horizontal, BlocksmithSpacing.lg)
                .padding(.vertical, BlocksmithSpacing.md)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func modpackRow(_ pack: Modpack) -> some View {
        let isInstalling = viewModel.installingModpackIDs.contains(pack.id)
        let progress = viewModel.modpackInstallProgress[pack.id]
        let installedCount = viewModel.installedInstanceCount(for: pack)

        return SurfaceCard {
            HStack(alignment: .center, spacing: BlocksmithSpacing.md) {
                packIcon(url: pack.iconURL)

                VStack(alignment: .leading, spacing: BlocksmithSpacing.xxs) {
                    HStack(spacing: BlocksmithSpacing.xs) {
                        Text(pack.title)
                            .font(.headline)
                            .lineLimit(1)

                        Text("by \(pack.author)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        if installedCount > 0 {
                            StatusBadge(
                                text: installedCount == 1 ? "Installed" : "Installed (\(installedCount))",
                                systemImage: "checkmark.circle.fill",
                                tint: .green
                            )
                        }
                    }

                    if !pack.summary.isEmpty {
                        Text(pack.summary)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack(spacing: BlocksmithSpacing.xs) {
                        Label(
                            "\(pack.downloadCount.formatted(.number.notation(.compactName))) downloads",
                            systemImage: "arrow.down.circle"
                        )
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text(pack.provider.displayName)

                        if let webURL = pack.webURL {
                            Text("·")
                                .foregroundStyle(.tertiary)
                            Link(destination: webURL) {
                                Image(systemName: "arrow.up.right.square")
                            }
                            .help("View on \(pack.provider.displayName)")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if isInstalling {
                    HStack(spacing: BlocksmithSpacing.xs) {
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(progressSubtitle(progress))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }

                        CircularProgressRing(
                            progress: progress?.fractionCompleted ?? 0.05,
                            size: 36,
                            lineWidth: 3.5
                        )
                    }
                    .fixedSize()
                } else {
                    installButton(for: pack, installedCount: installedCount)
                }
            }
        }
    }

    @ViewBuilder
    private func installButton(for pack: Modpack, installedCount: Int) -> some View {
        if installedCount > 0 {
            Button {
                Task { _ = await viewModel.installModpack(pack) }
            } label: {
                Text("Install Another")
                    .frame(minWidth: 96)
            }
            .buttonStyle(.bordered)
            .fixedSize()
        } else {
            Button {
                Task { _ = await viewModel.installModpack(pack) }
            } label: {
                Text("Install")
                    .frame(minWidth: 96)
            }
            .buttonStyle(.borderedProminent)
            .fixedSize()
        }
    }

    private func progressSubtitle(_ progress: ModpackInstallProgress?) -> String {
        guard let progress else { return "Preparing…" }
        if progress.stage == .downloadingFiles && progress.totalFiles > 0 {
            return "\(progress.completedFiles)/\(progress.totalFiles) files"
        }
        return progress.stage.displayTitle
    }

    private func packIcon(url: URL?) -> some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        fallbackPackIcon
                    }
                }
            } else {
                fallbackPackIcon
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

    private var fallbackPackIcon: some View {
        Image(systemName: "shippingbox.fill")
            .font(.title2)
            .foregroundStyle(Color.accentColor)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
