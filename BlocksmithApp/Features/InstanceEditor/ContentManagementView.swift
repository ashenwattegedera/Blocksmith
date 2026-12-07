import SwiftUI
import BlocksmithDomain

/// Per-instance Mods, Resource Packs, and Shader Packs tab inside `InstanceEditorView`.
struct ContentManagementView: View {
    @Bindable var viewModel: InstanceEditorViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: BlocksmithSpacing.sm) {
            HStack {
                Picker("Category", selection: $viewModel.selectedContentKind) {
                    ForEach(ContentKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()

                Spacer()

                Button {
                    Task { await viewModel.checkForContentUpdates() }
                } label: {
                    if viewModel.isCheckingContentUpdates {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label("Check Updates", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                .disabled(viewModel.isCheckingContentUpdates || viewModel.installedContent.isEmpty)
            }

            if let message = viewModel.contentStatusMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if viewModel.isLoadingContent {
                ProgressView("Loading...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.installedContent.isEmpty {
                ContentUnavailableView(
                    "No \(viewModel.selectedContentKind.displayName)",
                    systemImage: emptyIconName,
                    description: Text("Install \(viewModel.selectedContentKind.displayName.lowercased()) from the Mods sidebar screen.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(viewModel.installedContent) { item in
                    HStack(spacing: BlocksmithSpacing.sm) {
                        Toggle("", isOn: Binding(
                            get: { item.isEnabled },
                            set: { enabled in
                                Task { await viewModel.toggleContent(item, enabled: enabled) }
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.displayName)
                                .font(.body.weight(.medium))
                                .lineLimit(1)
                                .foregroundStyle(item.isEnabled ? .primary : .secondary)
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
                            Button("Update \(update.versionNumber)") {
                                Task { await viewModel.updateContent(item) }
                            }
                            .buttonStyle(.borderedProminent)
                            .fixedSize()
                        }

                        Button(role: .destructive) {
                            Task { await viewModel.removeContent(item) }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .fixedSize()
                    }
                }
                .listStyle(.inset)
            }
        }
        .padding(BlocksmithSpacing.md)
        .task(id: viewModel.selectedContentKind) {
            await viewModel.loadInstalledContent()
        }
    }

    private var emptyIconName: String {
        switch viewModel.selectedContentKind {
        case .mod: "puzzlepiece.extension"
        case .resourcePack: "paintbrush"
        case .shaderPack: "sparkles"
        }
    }
}
