import SwiftUI
import BlocksmithDomain

/// General instance identity, icon, Minecraft version, and mod loader settings.
struct GeneralSettingsView: View {
    @Bindable var viewModel: InstanceEditorViewModel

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
                    TextField("Loader Version", text: $viewModel.loaderVersion, prompt: Text("e.g. 0.16.9"))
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
    }
}
