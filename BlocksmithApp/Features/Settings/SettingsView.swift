import SwiftUI

/// Native macOS Settings scene (`⌘,`) with General, Minecraft, Java, Downloads, and Storage tabs.
struct SettingsView: View {
    @State private var viewModel: SettingsViewModel

    init(viewModel: SettingsViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        VStack(spacing: 0) {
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
        .frame(width: 680, height: 440)
        .task {
            await viewModel.load()
        }
    }

    private var sidebarRail: some View {
        VStack(alignment: .leading, spacing: BlocksmithSpacing.xxs) {
            ForEach(SettingsTab.allCases) { tab in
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
        .frame(width: 165)
        .frame(maxHeight: .infinity)
        .background(.quaternary.opacity(0.25))
    }

    @ViewBuilder
    private func tabContent(for tab: SettingsTab) -> some View {
        switch tab {
        case .general:
            generalTab
        case .minecraft:
            minecraftTab
        case .java:
            javaTab
        case .downloads:
            downloadsTab
        case .storage:
            storageTab
        }
    }

    private var generalTab: some View {
        Form {
            Section("Launch Behavior") {
                Toggle("Keep launcher open while playing", isOn: $viewModel.settings.keepLauncherOpenOnLaunch)
                Toggle("Show Console automatically on launch", isOn: $viewModel.settings.showConsoleOnLaunch)
            }

            Section("Diagnostics") {
                Stepper(
                    "Retained Log Files per Instance: \(viewModel.settings.retainedLogFilesPerInstance)",
                    value: $viewModel.settings.retainedLogFilesPerInstance,
                    in: 1...50
                )
            }
        }
        .formStyle(.grouped)
    }

    private var minecraftTab: some View {
        Form {
            Section("Default Memory Allocation") {
                Stepper(
                    "Minimum RAM (-Xms): \(viewModel.settings.defaultMinimumMemoryMB) MB",
                    value: $viewModel.settings.defaultMinimumMemoryMB,
                    in: 128...32768,
                    step: 256
                )
                Stepper(
                    "Maximum RAM (-Xmx): \(viewModel.settings.defaultMaximumMemoryMB) MB",
                    value: $viewModel.settings.defaultMaximumMemoryMB,
                    in: 256...65536,
                    step: 512
                )

                if !viewModel.memoryRangeIsValid {
                    Label("Default minimum memory must not exceed maximum memory.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section("Presets") {
                HStack(spacing: BlocksmithSpacing.xs) {
                    Button("2 GB") { viewModel.applyMemoryPreset(minimumMB: 512, maximumMB: 2048) }
                    Button("4 GB") { viewModel.applyMemoryPreset(minimumMB: 512, maximumMB: 4096) }
                    Button("8 GB") { viewModel.applyMemoryPreset(minimumMB: 1024, maximumMB: 8192) }
                    Button("16 GB") { viewModel.applyMemoryPreset(minimumMB: 2048, maximumMB: 16384) }
                }
                .buttonStyle(.bordered)
            }
        }
        .formStyle(.grouped)
    }

    private var javaTab: some View {
        Form {
            Section("Default System Java Override") {
                TextField(
                    "Java Executable Path",
                    text: $viewModel.defaultJavaPathText,
                    prompt: Text("Automatic metadata-driven detection")
                )
                .font(.body.monospaced())

                if !viewModel.defaultJavaPathText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button("Clear Global Override") {
                        viewModel.defaultJavaPathText = ""
                    }
                }
            }

            Section("Apple Silicon Runtime Detection") {
                JavaRuntimeDiscoverySection(
                    runtimes: viewModel.discoveredJavaRuntimes,
                    isDetecting: viewModel.isDetectingJava,
                    note: viewModel.javaDetectionNote,
                    selectedPath: viewModel.defaultJavaPathText,
                    onDetect: { Task { await viewModel.detectJavaRuntimes() } },
                    onSelect: { runtime in
                        viewModel.defaultJavaPathText = runtime.executableURL.path
                    }
                )
            }
        }
        .formStyle(.grouped)
        .task {
            if viewModel.discoveredJavaRuntimes.isEmpty {
                await viewModel.detectJavaRuntimes()
            }
        }
    }

    private var downloadsTab: some View {
        Form {
            Section("Transfer Concurrency") {
                Stepper(
                    "Max Concurrent Downloads: \(viewModel.settings.maxConcurrentDownloads)",
                    value: $viewModel.settings.maxConcurrentDownloads,
                    in: 1...16
                )
            }

            Section("Integrity & Caching") {
                Text("All client JARs, libraries, and asset objects are verified by SHA-1 in `staging/` before entering the shared cache (Milestone 4).")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var storageTab: some View {
        Form {
            Section("Active Application Support Root") {
                LabeledContent("Root Directory") {
                    Text(viewModel.storageRootPath)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }

                Button {
                    viewModel.openStorageRoot()
                } label: {
                    Label("Open in Finder", systemImage: "folder")
                }
            }

            Section("Custom Storage Root (Optional)") {
                TextField(
                    "Custom Root Path",
                    text: $viewModel.customStorageRootPathText,
                    prompt: Text("Default Application Support location")
                )
                .font(.body.monospaced())

                Text("Shared `assets/`, `libraries/`, and `versions/` are deduplicated across all instances while saves and mods stay isolated per instance.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var footerBar: some View {
        HStack(spacing: BlocksmithSpacing.sm) {
            if let error = viewModel.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            } else if let status = viewModel.statusMessage {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if viewModel.hasUnsavedChanges {
                StatusBadge(text: "Unsaved Changes", tint: .orange)
            }

            Spacer()

            if viewModel.hasUnsavedChanges {
                Button("Reset") {
                    viewModel.resetChanges()
                }
            }

            Button("Save Changes") {
                Task { await viewModel.save() }
            }
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.isSaving || !viewModel.memoryRangeIsValid || !viewModel.hasUnsavedChanges)
        }
        .padding(.horizontal, BlocksmithSpacing.lg)
        .padding(.vertical, BlocksmithSpacing.sm)
        .fixedSize(horizontal: false, vertical: true)
    }
}
