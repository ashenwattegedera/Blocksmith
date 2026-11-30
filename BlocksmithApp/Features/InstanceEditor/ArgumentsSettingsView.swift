import SwiftUI

/// Per-instance JVM and Minecraft argument overrides.
struct ArgumentsSettingsView: View {
    @Bindable var viewModel: InstanceEditorViewModel

    var body: some View {
        Form {
            Section {
                TextEditor(text: $viewModel.jvmArgumentsText)
                    .font(.body.monospaced())
                    .frame(minHeight: 90)
            } header: {
                Text("Additional JVM Arguments (one per line)")
            } footer: {
                Text("Passed directly to `java` as an explicit argument array before the main class—never evaluated through a shell.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                TextEditor(text: $viewModel.gameArgumentsText)
                    .font(.body.monospaced())
                    .frame(minHeight: 80)
            } header: {
                Text("Additional Game Arguments (one per line)")
            } footer: {
                Text("Appended after Mojang-resolved game arguments (e.g. `--quickPlaySingleplayer`).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
