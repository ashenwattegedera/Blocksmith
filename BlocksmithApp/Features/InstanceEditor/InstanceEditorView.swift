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

            HStack(spacing: 0) {
                sidebarRail

                Divider()

                tabContent(for: viewModel.selectedTab)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            footerBar
        }
        .frame(width: 720, height: 520)
    }

    private var sidebarRail: some View {
        VStack(alignment: .leading, spacing: BlocksmithSpacing.xxs) {
            ForEach(InstanceEditorTab.allCases) { tab in
                let isSelected = viewModel.selectedTab == tab
                Button {
                    viewModel.selectedTab = tab
                } label: {
                    Label(tab.title, systemImage: tab.systemImage)
                        .font(.subheadline.weight(isSelected ? .semibold : .regular))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, BlocksmithSpacing.sm)
                        .padding(.vertical, BlocksmithSpacing.xs)
                        .foregroundStyle(isSelected ? Color.accentColor : .primary)
                        .background(
                            isSelected ? Color.accentColor.opacity(0.16) : Color.clear,
                            in: RoundedRectangle(cornerRadius: BlocksmithRadius.sm)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: BlocksmithRadius.sm))
                }
                .buttonStyle(.plain)
            }

            Spacer()
        }
        .padding(BlocksmithSpacing.sm)
        .frame(width: 170)
        .frame(maxHeight: .infinity)
        .background(.quaternary.opacity(0.25))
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
        .fixedSize(horizontal: false, vertical: true)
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
        .fixedSize(horizontal: false, vertical: true)
    }
}
