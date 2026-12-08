import SwiftUI

/// Native Downloads screen tracking active, completed, and failed transfers.
struct DownloadsView: View {
    @Bindable var viewModel: DownloadsViewModel

    var body: some View {
        VStack(spacing: 0) {
            if viewModel.isInstalling || !viewModel.items.isEmpty || viewModel.errorMessage != nil {
                batchSummaryBar
                Divider()
            }

            if let errorMessage = viewModel.errorMessage {
                errorBanner(message: errorMessage)
                Divider()
            }

            if viewModel.filteredItems.isEmpty && !viewModel.isInstalling {
                emptyStateView
            } else {
                ScrollView {
                    LazyVStack(spacing: BlocksmithSpacing.xs) {
                        ForEach(viewModel.filteredItems) { item in
                            DownloadProgressRow(
                                item: item,
                                canRetry: viewModel.canRetry,
                                onCancel: { viewModel.cancelItem(id: item.id) },
                                onRetry: { viewModel.retryItem(id: item.id) }
                            )
                        }
                    }
                    .padding(BlocksmithSpacing.lg)
                }
            }
        }
        .navigationTitle("Downloads")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Picker("Filter", selection: $viewModel.filter) {
                    ForEach(DownloadFilter.allCases) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                .pickerStyle(.segmented)

                Button("Cancel All") {
                    viewModel.cancelAll()
                }
                .disabled(!viewModel.isInstalling && viewModel.activeCount == 0)

                Button("Clear Finished") {
                    viewModel.clearCompleted()
                }
                .disabled(!viewModel.items.contains { $0.status.isFinished })
            }
        }
    }

    private var batchSummaryBar: some View {
        VStack(alignment: .leading, spacing: BlocksmithSpacing.xs) {
            HStack {
                SectionHeader(
                    title: viewModel.activeInstanceName.map { "Installing \($0)" } ?? "Installation Progress",
                    subtitle: summarySubtitle
                )

                Spacer()

                Text("\(Int(viewModel.overallProgress * 100))%")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(.secondary)

                if viewModel.isInstalling || viewModel.activeCount > 0 {
                    Button("Cancel All", role: .destructive) {
                        viewModel.cancelAll()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if viewModel.items.contains(where: { $0.status.isFinished }) {
                    Button("Clear Finished") {
                        viewModel.clearCompleted()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            if viewModel.isInstalling && viewModel.items.isEmpty {
                ProgressView()
                    .progressViewStyle(.linear)
            } else {
                ProgressView(value: viewModel.overallProgress)
                    .progressViewStyle(.linear)
            }
        }
        .padding(.horizontal, BlocksmithSpacing.lg)
        .padding(.vertical, BlocksmithSpacing.md)
        .background(.quaternary.opacity(0.4))
    }

    private var summarySubtitle: String {
        let counts = "\(viewModel.activeCount) active · \(viewModel.failedCount) failed · \(viewModel.items.count) total"
        if let stage = viewModel.currentStage {
            return "\(stage.displayTitle) · \(counts)"
        }
        return counts
    }

    private func errorBanner(message: String) -> some View {
        HStack(spacing: BlocksmithSpacing.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.primary)
            Spacer()
        }
        .padding(.horizontal, BlocksmithSpacing.lg)
        .padding(.vertical, BlocksmithSpacing.sm)
        .background(.red.opacity(0.1))
    }

    private var emptyStateView: some View {
        ContentUnavailableView(
            viewModel.items.isEmpty ? "No Active Downloads" : "No Matching Transfers",
            systemImage: "arrow.down.circle",
            description: Text(
                viewModel.items.isEmpty
                    ? "Select an instance and choose Install / Verify Files to download Minecraft artifacts."
                    : "No transfers match the selected filter."
            )
        )
    }
}
