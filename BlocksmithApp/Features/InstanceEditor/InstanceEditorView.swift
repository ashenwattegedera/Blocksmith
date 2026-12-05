import SwiftUI

/// Tabbed macOS inspector sheet for editing an independent `MinecraftInstance`.
struct InstanceEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: InstanceEditorViewModel

    init(viewModel: InstanceEditorViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            Divider()

            TabView(selection: $viewModel.selectedTab) {
                ForEach(InstanceEditorTab.allCases) { tab in
                    tabContent(for: tab)
                        .tabItem {
                            Label(tab.title, systemImage: tab.systemImage)
                        }
                        .tag(tab)
                }
            }
            .padding(.top, BlocksmithSpacing.xs)

            Divider()

            footerBar
        }
        .frame(width: 600, height: 480)
    }

    private var headerBar: some View {
        HStack(spacing: BlocksmithSpacing.sm) {
            Image(systemName: viewModel.displayIconName)
                .font(.title2)
                .foregroundStyle(Color.accentColor)
                .frame(width: 36, height: 36)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: BlocksmithRadius.sm))

            SectionHeader(
                title: viewModel.name.isEmpty ? viewModel.originalInstance.name : viewModel.name,
                subtitle: "Minecraft \(viewModel.gameVersion)"
            )

            Spacer()

            if viewModel.hasUnsavedChanges {
                StatusBadge(text: "Edited", tint: .orange)
            }
        }
        .padding(.horizontal, BlocksmithSpacing.lg)
        .padding(.vertical, BlocksmithSpacing.sm)
    }

    @ViewBuilder
    private func tabContent(for tab: InstanceEditorTab) -> some View {
        switch tab {
        case .general:
            GeneralSettingsView(viewModel: viewModel)
        case .content:
            ContentManagementView(viewModel: viewModel)
        case .java:
            JavaSettingsView(viewModel: viewModel)
        case .memory:
            MemorySettingsView(viewModel: viewModel)
        case .arguments:
            ArgumentsSettingsView(viewModel: viewModel)
        case .directory:
            DirectorySettingsView(viewModel: viewModel)
        }
    }

    private var footerBar: some View {
        HStack(spacing: BlocksmithSpacing.sm) {
            if let errorMessage = viewModel.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }

            Spacer()

            if viewModel.hasUnsavedChanges {
                Button("Reset") {
                    viewModel.resetChanges()
                }
            }

            Button("Cancel") {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)

            Button("Save") {
                Task {
                    if await viewModel.save() {
                        dismiss()
                    }
                }
            }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.isSaving || !viewModel.hasUnsavedChanges || !viewModel.memoryRangeIsValid)
        }
        .padding(.horizontal, BlocksmithSpacing.lg)
        .padding(.vertical, BlocksmithSpacing.sm)
    }
}
