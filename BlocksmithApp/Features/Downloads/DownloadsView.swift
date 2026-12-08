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
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                .labelsHidden()
            }
        }
    }

    private var batchSummaryBar: some View {
        VStack(alignment: .leading, spacing: BlocksmithSpacing.xs) {
            if viewModel.isInstallationComplete {
                HStack(spacing: BlocksmithSpacing.sm) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.green)

                    SectionHeader(
                        title: viewModel.activeInstanceName.map { "\($0) Ready" } ?? "Installation Complete",
                        subtitle: completedSubtitle
                    )

                    Spacer()

                    StatusBadge(text: "Complete", systemImage: "checkmark.circle.fill", tint: .green)

                    if !viewModel.items.isEmpty {
                        Button("Clear Finished") {
                            viewModel.clearCompleted()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }

                ProgressView(value: 1.0)
                    .progressViewStyle(.linear)
                    .tint(.green)
            } else {
                HStack(spacing: BlocksmithSpacing.sm) {
                    if !viewModel.isInstalling && viewModel.failedCount > 0 {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.title3)
                            .foregroundStyle(.orange)
                    }

                    SectionHeader(
                        title: activeSummaryTitle,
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
        }
        .padding(.horizontal, BlocksmithSpacing.lg)
        .padding(.vertical, BlocksmithSpacing.md)
        .background(.quaternary.opacity(0.4))
        .fixedSize(horizontal: false, vertical: true)
    }

    private var activeSummaryTitle: String {
        if !viewModel.isInstalling && viewModel.failedCount > 0 {
            return viewModel.activeInstanceName.map { "\($0) Incomplete" } ?? "Installation Incomplete"
        }
        return viewModel.activeInstanceName.map { "Installing \($0)" } ?? "Installation Progress"
    }

    private var completedSubtitle: String {
        if viewModel.completedCount > 0 {
            let count = viewModel.completedCount.formatted()
            return "\(count) \(viewModel.completedCount == 1 ? "file" : "files") verified · Ready to play"
        }
        return "All required files verified · Ready to play"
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
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var emptyStateView: some View {
        if viewModel.isInstallationComplete && viewModel.filter == .active {
            ContentUnavailableView {
                Label("All Downloads Complete", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } description: {
                Text(
                    viewModel.completedCount > 0
                        ? "\(viewModel.completedCount.formatted()) \(viewModel.completedCount == 1 ? "file" : "files") downloaded and verified. No active transfers remaining."
                        : "All required files are downloaded and verified. No active transfers remaining."
                )
            } actions: {
                HStack(spacing: BlocksmithSpacing.sm) {
                    if viewModel.completedCount > 0 {
                        Button("View Completed (\(viewModel.completedCount.formatted()))") {
                            viewModel.filter = .completed
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    if !viewModel.items.isEmpty {
                        Button("Clear Finished") {
                            viewModel.clearCompleted()
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
        } else if viewModel.items.isEmpty {
            ContentUnavailableView(
                "No Active Downloads",
                systemImage: "arrow.down.circle",
                description: Text("Select an instance and choose Install / Verify Files to download Minecraft artifacts.")
            )
        } else {
            ContentUnavailableView {
                Label("No Matching Transfers", systemImage: "line.3.horizontal.decrease.circle")
            } description: {
                Text("No transfers match the selected filter.")
            } actions: {
                Button("Show All (\(viewModel.items.count.formatted()))") {
                    viewModel.filter = .all
                }
                .buttonStyle(.bordered)
            }
        }
    }
}
