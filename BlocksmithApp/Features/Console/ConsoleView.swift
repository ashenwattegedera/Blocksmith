import SwiftUI

/// Native live log viewer with filtering, auto-scroll, and export.
struct ConsoleView: View {
    @Environment(\.openURL) private var openURL
    @Bindable var viewModel: ConsoleViewModel

    var body: some View {
        VStack(spacing: 0) {
            if viewModel.isProcessRunning || (viewModel.lastExitCode != nil && viewModel.lastExitCode != 0) {
                processStatusBar
                Divider()
            }

            if viewModel.filteredEntries.isEmpty {
                emptyStateView
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(viewModel.filteredEntries) { entry in
                                LogEntryView(entry: entry)
                                    .id(entry.id)
                            }
                        }
                        .padding(BlocksmithSpacing.md)
                    }
                    .onChange(of: viewModel.filteredEntries.last?.id) { _, lastID in
                        guard viewModel.isAutoScrollEnabled, let lastID else { return }
                        withAnimation(.easeOut(duration: 0.15)) {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                }
            }
        }
        .navigationTitle("Console")
        .searchable(text: $viewModel.searchText, prompt: "Search logs")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Picker("Minimum Level", selection: $viewModel.minimumLevel) {
                    ForEach(ConsoleLogLevel.allCases) { level in
                        Text(level.title).tag(level)
                    }
                }
                .help("Filter logs by minimum severity")

                Toggle(isOn: $viewModel.isAutoScrollEnabled) {
                    Label("Auto-Scroll", systemImage: "arrow.down.to.line")
                }
                .help("Follow newest log lines")

                ShareLink(item: viewModel.formattedExportText) {
                    Label("Export Logs", systemImage: "square.and.arrow.up")
                }
                .disabled(viewModel.filteredEntries.isEmpty)
                .help("Copy or share visible log lines")

                Button {
                    viewModel.clear()
                } label: {
                    Label("Clear", systemImage: "trash")
                }
                .disabled(viewModel.entries.isEmpty)
                .help("Clear console output")
            }
        }
    }

    @ViewBuilder
    private var processStatusBar: some View {
        if viewModel.isProcessRunning {
            HStack(spacing: BlocksmithSpacing.sm) {
                StatusBadge(text: "Running", tint: .green)
                Text(viewModel.activeInstanceName ?? "Minecraft")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Button("Stop Process", role: .destructive) {
                    Task { await viewModel.stopActiveProcess(force: false) }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, BlocksmithSpacing.lg)
            .padding(.vertical, BlocksmithSpacing.sm)
            .background(.quaternary.opacity(0.4))
        } else if let exitCode = viewModel.lastExitCode, exitCode != 0 {
            HStack(spacing: BlocksmithSpacing.sm) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                Text("\(viewModel.activeInstanceName ?? "Minecraft") exited unexpectedly with status code \(exitCode).")
                    .font(.subheadline)
                Spacer()
                if let crashURL = viewModel.crashReportURL {
                    Button("Open Crash Report") {
                        openURL(crashURL)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(.horizontal, BlocksmithSpacing.lg)
            .padding(.vertical, BlocksmithSpacing.sm)
            .background(.red.opacity(0.1))
        }
    }

    private var emptyStateView: some View {
        ContentUnavailableView(
            viewModel.entries.isEmpty ? "Console Idle" : "No Matching Log Lines",
            systemImage: "terminal",
            description: Text(
                viewModel.entries.isEmpty
                    ? "Launch an instance to stream live Minecraft stdout, stderr, and crash diagnostics here."
                    : "No log lines match the current filter."
            )
        )
    }
}
