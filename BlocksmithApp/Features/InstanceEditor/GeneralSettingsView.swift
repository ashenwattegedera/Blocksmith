import SwiftUI
import BlocksmithDomain

/// General instance identity, icon, Minecraft version, and mod loader settings.
struct GeneralSettingsView: View {
    @Bindable var viewModel: InstanceEditorViewModel
    @State private var useManualLoaderVersion = false

    var body: some View {
        Form {
            Section("Identity") {
                TextField("Instance Name", text: $viewModel.name)

                Picker("Icon", selection: $viewModel.iconName) {
                    Text("Automatic").tag(String?.none)
                    ForEach(BlocksmithIcons.instancePresets, id: \.self) { symbol in
                        Label(symbol, systemImage: symbol)
                            .tag(Optional(symbol))
                    }
                }
            }

            Section("Game & Mod Loader") {
                TextField("Minecraft Version", text: $viewModel.gameVersion, prompt: Text("1.21.4"))

                Picker("Mod Loader", selection: $viewModel.loaderType) {
                    ForEach(LoaderConfiguration.LoaderType.allCases, id: \.self) { type in
                        Text(type.displayName).tag(type)
                    }
                }

                if viewModel.loaderType.isModded {
                    if !viewModel.availableLoaderVersions.isEmpty && !useManualLoaderVersion {
                        HStack {
                            Picker("Loader Version", selection: $viewModel.loaderVersion) {
                                ForEach(viewModel.availableLoaderVersions) { version in
                                    Text(version.displayLabel).tag(version.version)
                                }
                            }

                            Button {
                                Task { await viewModel.loadAvailableLoaderVersions(forceRefresh: true) }
                            } label: {
                                Image(systemName: "arrow.clockwise")
                            }
                            .buttonStyle(.borderless)
                            .disabled(viewModel.isLoadingLoaderVersions)
                            .help("Refresh available \(viewModel.loaderType.displayName) versions")
                        }
                    } else {
                        HStack {
                            TextField("Loader Version", text: $viewModel.loaderVersion, prompt: Text("e.g. 0.16.9"))
                            if viewModel.isLoadingLoaderVersions {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Button {
                                    Task { await viewModel.loadAvailableLoaderVersions(forceRefresh: true) }
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                }
                                .buttonStyle(.borderless)
                                .help("Fetch \(viewModel.loaderType.displayName) versions")
                            }
                        }
                    }

                    if !viewModel.availableLoaderVersions.isEmpty {
                        Toggle("Enter loader version manually", isOn: $useManualLoaderVersion)
                            .font(.caption)
                    }

                    if let note = viewModel.loaderVersionNote {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if viewModel.hasLoaderOrVersionChanges {
                    Label(
                        "Save your changes and run Install / Verify Files to apply the updated loader profile.",
                        systemImage: "arrow.down.circle"
                    )
                    .font(.caption)
                    .foregroundStyle(.orange)
                }
            }

            Section("Metadata") {
                LabeledContent("Instance ID") {
                    Text(viewModel.originalInstance.id.uuidString)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .foregroundStyle(.secondary)
                }

                LabeledContent("Created") {
                    Text(viewModel.originalInstance.createdAt.formatted(date: .abbreviated, time: .shortened))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .task(id: "\(viewModel.loaderType.rawValue)-\(viewModel.gameVersion)") {
            await viewModel.loadAvailableLoaderVersions()
        }
    }
}
