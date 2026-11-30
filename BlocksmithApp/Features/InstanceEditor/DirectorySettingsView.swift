import SwiftUI

/// Per-instance game working directory settings and Finder reveal action.
struct DirectorySettingsView: View {
    @Environment(\.openURL) private var openURL
    @Bindable var viewModel: InstanceEditorViewModel

    var body: some View {
        Form {
            Section("Game Directory") {
                TextField("Relative Path", text: $viewModel.relativeGameDirectory)
                    .font(.body.monospaced())

                LabeledContent("Resolved Path") {
                    Text(viewModel.resolvedGameDirectoryURL.path)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }

                Button {
                    openURL(viewModel.resolvedGameDirectoryURL)
                } label: {
                    Label("Open in Finder", systemImage: "folder")
                }
            }

            Section("Isolated Instance Folders") {
                Text("Worlds (`saves/`), mods (`mods/`), configs (`config/`), resource packs, and shader packs remain isolated inside this instance directory, while assets and libraries are shared globally.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
