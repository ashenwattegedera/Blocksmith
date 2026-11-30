import SwiftUI

/// Native live log viewer with filtering, auto-scroll, and export.
struct ConsoleView: View {
    @Bindable var viewModel: ConsoleViewModel

    var body: some View {
        Group {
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

    private var emptyStateView: some View {
        ContentUnavailableView(
            viewModel.entries.isEmpty ? "Console Idle" : "No Matching Log Lines",
            systemImage: "terminal",
            description: Text(
                viewModel.entries.isEmpty
                    ? "Live Minecraft stdout, stderr, and crash diagnostics will stream here in Milestone 5."
                    : "No log lines match the current filter."
            )
        )
    }
}
