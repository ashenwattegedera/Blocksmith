import SwiftUI

/// Per-instance JVM heap memory settings (`-Xms` and `-Xmx`).
struct MemorySettingsView: View {
    @Bindable var viewModel: InstanceEditorViewModel

    var body: some View {
        Form {
            Section("Heap Allocation") {
                Stepper(
                    "Minimum RAM (-Xms): \(viewModel.minimumMemoryMB) MB",
                    value: $viewModel.minimumMemoryMB,
                    in: 128...32768,
                    step: 256
                )

                Stepper(
                    "Maximum RAM (-Xmx): \(viewModel.maximumMemoryMB) MB",
                    value: $viewModel.maximumMemoryMB,
                    in: 256...65536,
                    step: 512
                )

                if !viewModel.memoryRangeIsValid {
                    Label("Minimum memory must not exceed maximum memory.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section("Quick Presets") {
                HStack(spacing: BlocksmithSpacing.xs) {
                    presetButton(title: "2 GB", minMB: 512, maxMB: 2048)
                    presetButton(title: "4 GB", minMB: 512, maxMB: 4096)
                    presetButton(title: "8 GB", minMB: 1024, maxMB: 8192)
                    presetButton(title: "16 GB", minMB: 2048, maxMB: 16384)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func presetButton(title: String, minMB: Int, maxMB: Int) -> some View {
        Button(title) {
            viewModel.applyMemoryPreset(minimumMB: minMB, maximumMB: maxMB)
        }
        .buttonStyle(.bordered)
    }
}
