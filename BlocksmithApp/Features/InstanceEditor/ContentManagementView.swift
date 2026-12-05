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
                .frame(maxWidth: 320)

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
                    systemImage: "puzzlepiece.extension",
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

                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.displayName)
                                .font(.body.weight(.medium))
                                .foregroundStyle(item.isEnabled ? .primary : .secondary)
                            Text(item.filename)
                                .font(.caption.monospaced())
                                .foregroundStyle(.tertiary)
                        }

                        Spacer()

                        if let update = item.availableUpdate {
                            Button("Update \(update.versionNumber)") {
                                Task { await viewModel.updateContent(item) }
                            }
                            .buttonStyle(.borderedProminent)
                        }

                        Button(role: .destructive) {
                            Task { await viewModel.removeContent(item) }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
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
}
