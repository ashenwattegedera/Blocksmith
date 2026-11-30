import SwiftUI

/// Native Downloads screen tracking active, completed, and failed transfers.
struct DownloadsView: View {
    @Bindable var viewModel: DownloadsViewModel

    var body: some View {
        VStack(spacing: 0) {
            if !viewModel.items.isEmpty {
                batchSummaryBar
                Divider()
            }

            if viewModel.filteredItems.isEmpty {
                emptyStateView
            } else {
                ScrollView {
                    LazyVStack(spacing: BlocksmithSpacing.xs) {
                        ForEach(viewModel.filteredItems) { item in
                            DownloadProgressRow(
                                item: item,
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
                .disabled(viewModel.activeCount == 0)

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
                    title: "Installation Progress",
                    subtitle: "\(viewModel.activeCount) active · \(viewModel.failedCount) failed · \(viewModel.items.count) total"
                )

                Spacer()

                Text("\(Int(viewModel.overallProgress * 100))%")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            ProgressView(value: viewModel.overallProgress)
                .progressViewStyle(.linear)
        }
        .padding(.horizontal, BlocksmithSpacing.lg)
        .padding(.vertical, BlocksmithSpacing.md)
        .background(.quaternary.opacity(0.4))
    }

    private var emptyStateView: some View {
        ContentUnavailableView(
            viewModel.items.isEmpty ? "No Active Downloads" : "No Matching Transfers",
            systemImage: "arrow.down.circle",
            description: Text(
                viewModel.items.isEmpty
                    ? "Mojang client, library, and asset downloads will stream here in Milestone 4."
                    : "No transfers match the selected filter."
            )
        )
    }
}
