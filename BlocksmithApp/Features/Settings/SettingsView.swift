import SwiftUI

/// Native macOS Settings scene (`⌘,`) skeleton for Milestone 1.
struct SettingsView: View {
    @State private var viewModel: SettingsViewModel

    init(viewModel: SettingsViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        TabView {
            generalTab
                .tabItem {
                    Label("General", systemImage: "gearshape")
                }

            storageTab
                .tabItem {
                    Label("Storage", systemImage: "internaldrive")
                }
        }
        .frame(width: 520, height: 340)
        .task {
            await viewModel.load()
        }
    }

    private var generalTab: some View {
        Form {
            Section("Default Memory Allocation") {
                Stepper(
                    "Minimum RAM: \(viewModel.settings.defaultMinimumMemoryMB) MB",
                    value: $viewModel.settings.defaultMinimumMemoryMB,
                    in: 256...16384,
                    step: 256
                )
                Stepper(
                    "Maximum RAM: \(viewModel.settings.defaultMaximumMemoryMB) MB",
                    value: $viewModel.settings.defaultMaximumMemoryMB,
                    in: 512...32768,
                    step: 512
                )
            }

            Section("Downloads & Launch") {
                Stepper(
                    "Max Concurrent Downloads: \(viewModel.settings.maxConcurrentDownloads)",
                    value: $viewModel.settings.maxConcurrentDownloads,
                    in: 1...16
                )
                Toggle("Keep launcher open while playing", isOn: $viewModel.settings.keepLauncherOpenOnLaunch)
                Toggle("Show Console on launch", isOn: $viewModel.settings.showConsoleOnLaunch)
            }

            HStack {
                if let error = viewModel.errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                } else if let status = viewModel.statusMessage {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button("Save Changes") {
                    Task { await viewModel.save() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isSaving)
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private var storageTab: some View {
        Form {
            Section("Application Support Location") {
                LabeledContent("Root Directory") {
                    Text(viewModel.storageRootPath)
                        .textSelection(.enabled)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }
}
