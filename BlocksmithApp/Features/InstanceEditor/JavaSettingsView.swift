import SwiftUI

/// Per-instance Java executable override settings.
struct JavaSettingsView: View {
    @Bindable var viewModel: InstanceEditorViewModel

    var body: some View {
        Form {
            Section("Java Runtime Override") {
                TextField(
                    "Java Executable Path",
                    text: $viewModel.javaPathString,
                    prompt: Text("Automatic (recommended)")
                )
                .font(.body.monospaced())

                if !viewModel.javaPathString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button("Clear Override") {
                        viewModel.javaPathString = ""
                    }
                }
            }

            Section("Automatic Compatibility") {
                Label {
                    Text("When left blank, Blocksmith selects an Apple Silicon system JDK matching the Minecraft version's declared Java requirement via `/usr/libexec/java_home` (coming in Milestone 5).")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } icon: {
                    Image(systemName: "cpu")
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
        .formStyle(.grouped)
    }
}
