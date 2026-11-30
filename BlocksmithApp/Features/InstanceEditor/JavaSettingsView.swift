import SwiftUI
import BlocksmithDomain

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

            Section("Detected System Runtimes") {
                JavaRuntimeDiscoverySection(
                    runtimes: viewModel.discoveredJavaRuntimes,
                    isDetecting: viewModel.isDetectingJava,
                    note: viewModel.javaDetectionNote,
                    selectedPath: viewModel.javaPathString,
                    onDetect: { Task { await viewModel.detectJavaRuntimes() } },
                    onSelect: { runtime in
                        viewModel.javaPathString = runtime.executableURL.path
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
}

/// Shared UI section displaying detected system JDKs with one-click selection.
struct JavaRuntimeDiscoverySection: View {
    let runtimes: [JavaRuntime]
    let isDetecting: Bool
    let note: String?
    let selectedPath: String
    let onDetect: () -> Void
    let onSelect: (JavaRuntime) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: BlocksmithSpacing.sm) {
            HStack {
                Label {
                    Text("When left blank, Blocksmith selects an Apple Silicon system JDK matching the Minecraft version's declared Java requirement.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } icon: {
                    Image(systemName: "cpu")
                        .foregroundStyle(Color.accentColor)
                }

                Spacer()

                Button(isDetecting ? "Scanning…" : "Detect System Java", action: onDetect)
                    .disabled(isDetecting)
            }

            if let note {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ForEach(runtimes) { runtime in
                HStack(spacing: BlocksmithSpacing.sm) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: BlocksmithSpacing.xs) {
                            Text("Java \(runtime.majorVersion) (\(runtime.versionString))")
                                .font(.subheadline.weight(.medium))
                            StatusBadge(
                                text: runtime.architecture.displayName,
                                tint: runtime.architecture.supportsAppleSiliconNative ? .accentColor : .orange
                            )
                        }
                        Text("\(runtime.vendor) · \(runtime.executableURL.path)")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    Spacer()

                    let isSelected = selectedPath.trimmingCharacters(in: .whitespacesAndNewlines) == runtime.executableURL.path
                    Button(isSelected ? "Selected" : "Use") {
                        onSelect(runtime)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(isSelected)
                }
            }
        }
    }
}
