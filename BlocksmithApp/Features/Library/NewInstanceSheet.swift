import SwiftUI
import BlocksmithDomain

/// Sheet for creating a new persisted `MinecraftInstance`.
struct NewInstanceSheet: View {
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var gameVersion = "1.21.4"
    @State private var selectedLoaderType: LoaderConfiguration.LoaderType = .vanilla
    @State private var loaderVersion = "0.16.9"
    @State private var isSubmitting = false

    let onCreate: (String, String, LoaderConfiguration?) async -> Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New Minecraft Instance")
                .font(.title2.bold())

            Form {
                TextField("Name", text: $name, prompt: Text("e.g. Fabric Survival"))
                TextField("Minecraft Version", text: $gameVersion, prompt: Text("1.21.4"))

                Picker("Mod Loader", selection: $selectedLoaderType) {
                    ForEach(LoaderConfiguration.LoaderType.allCases, id: \.self) { type in
                        Text(type.displayName).tag(type)
                    }
                }

                if selectedLoaderType.isModded {
                    TextField("Loader Version", text: $loaderVersion)
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Create") {
                    Task {
                        isSubmitting = true
                        let loader: LoaderConfiguration? = selectedLoaderType.isModded
                            ? LoaderConfiguration(type: selectedLoaderType, version: loaderVersion)
                            : nil
                        let succeeded = await onCreate(name, gameVersion, loader)
                        isSubmitting = false
                        if succeeded {
                            dismiss()
                        }
                    }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(isSubmitting || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}
