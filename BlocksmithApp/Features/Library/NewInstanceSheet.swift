import SwiftUI
import BlocksmithDomain
import BlocksmithApplication

/// Native wizard sheet for creating a new persisted `MinecraftInstance`.
struct NewInstanceSheet: View {
    @Environment(\.dismiss) private var dismiss

    let availableVersions: [VersionManifest.Summary]
    let isLoadingVersions: Bool
    let onRefreshVersions: () async -> Void
    let onCreate: (CreateInstanceRequest) async -> Bool

    @State private var name = ""
    @State private var gameVersion = "1.21.4"
    @State private var useCustomVersionEntry = false
    @State private var includeSnapshots = false
    @State private var selectedLoaderType: LoaderConfiguration.LoaderType = .vanilla
    @State private var loaderVersion = "0.16.9"
    @State private var selectedIconName: String?
    @State private var minimumMemoryMB: Int
    @State private var maximumMemoryMB: Int
    @State private var isSubmitting = false

    init(
        availableVersions: [VersionManifest.Summary] = [],
        isLoadingVersions: Bool = false,
        defaultMinimumMemoryMB: Int = MinecraftInstance.defaultMinimumMemoryMB,
        defaultMaximumMemoryMB: Int = MinecraftInstance.defaultMaximumMemoryMB,
        onRefreshVersions: @escaping () async -> Void = {},
        onCreate: @escaping (CreateInstanceRequest) async -> Bool
    ) {
        self.availableVersions = availableVersions
        self.isLoadingVersions = isLoadingVersions
        self.onRefreshVersions = onRefreshVersions
        self.onCreate = onCreate
        _minimumMemoryMB = State(initialValue: defaultMinimumMemoryMB)
        _maximumMemoryMB = State(initialValue: defaultMaximumMemoryMB)
    }

    private var filteredVersions: [VersionManifest.Summary] {
        availableVersions.filter { summary in
            if summary.type == .release { return true }
            return includeSnapshots && summary.type == .snapshot
        }
    }

    private var memoryRangeIsValid: Bool {
        minimumMemoryMB >= 128 && minimumMemoryMB <= maximumMemoryMB
    }

    private var canCreate: Bool {
        !isSubmitting
            && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !gameVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && memoryRangeIsValid
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: BlocksmithSpacing.sm) {
                Image(systemName: selectedIconName ?? (selectedLoaderType.isModded ? "puzzlepiece.extension.fill" : "cube.fill"))
                    .font(.system(size: 24))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 40, height: 40)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: BlocksmithRadius.md))

                VStack(alignment: .leading, spacing: 2) {
                    Text("New Minecraft Instance")
                        .font(.title2.bold())
                    Text("Create an isolated game directory sharing global cache and libraries.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Form {
                Section("Identity & Icon") {
                    TextField("Name", text: $name, prompt: Text("e.g. Fabric Survival"))

                    Picker("Icon", selection: $selectedIconName) {
                        Text("Automatic").tag(String?.none)
                        ForEach(BlocksmithIcons.instancePresets, id: \.self) { symbol in
                            Label(symbol, systemImage: symbol)
                                .tag(Optional(symbol))
                        }
                    }
                }

                Section("Minecraft Version & Loader") {
                    if !filteredVersions.isEmpty && !useCustomVersionEntry {
                        HStack {
                            Picker("Version", selection: $gameVersion) {
                                ForEach(filteredVersions) { summary in
                                    Text(versionLabel(for: summary)).tag(summary.id)
                                }
                            }

                            Button {
                                Task { await onRefreshVersions() }
                            } label: {
                                Image(systemName: "arrow.clockwise")
                            }
                            .buttonStyle(.borderless)
                            .disabled(isLoadingVersions)
                            .help("Refresh Mojang version manifest")
                        }

                        Toggle("Include Snapshots", isOn: $includeSnapshots)
                    } else {
                        HStack {
                            TextField("Minecraft Version", text: $gameVersion, prompt: Text("1.21.4"))
                            if isLoadingVersions {
                                ProgressView()
                                    .controlSize(.small)
                            }
                        }
                    }

                    if !filteredVersions.isEmpty {
                        Toggle("Enter version ID manually", isOn: $useCustomVersionEntry)
                            .font(.caption)
                    }

                    Picker("Mod Loader", selection: $selectedLoaderType) {
                        ForEach(LoaderConfiguration.LoaderType.allCases, id: \.self) { type in
                            Text(type.displayName).tag(type)
                        }
                    }

                    if selectedLoaderType.isModded {
                        TextField("Loader Version", text: $loaderVersion, prompt: Text("e.g. 0.16.9"))
                    }
                }

                Section("Memory Defaults") {
                    Stepper(
                        "Minimum RAM (-Xms): \(minimumMemoryMB) MB",
                        value: $minimumMemoryMB,
                        in: 128...32768,
                        step: 256
                    )
                    Stepper(
                        "Maximum RAM (-Xmx): \(maximumMemoryMB) MB",
                        value: $maximumMemoryMB,
                        in: 256...65536,
                        step: 512
                    )

                    HStack(spacing: BlocksmithSpacing.xs) {
                        Button("2 GB") { applyPreset(minMB: 512, maxMB: 2048) }
                        Button("4 GB") { applyPreset(minMB: 512, maxMB: 4096) }
                        Button("8 GB") { applyPreset(minMB: 1024, maxMB: 8192) }
                        Button("16 GB") { applyPreset(minMB: 2048, maxMB: 16384) }
                    }
                    .buttonStyle(.bordered)

                    if !memoryRangeIsValid {
                        Label("Minimum RAM cannot exceed Maximum RAM.", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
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
                        let defaultIcon = selectedIconName ?? (selectedLoaderType.isModded ? "puzzlepiece.extension.fill" : "cube.fill")
                        let request = CreateInstanceRequest(
                            name: name,
                            gameVersion: gameVersion,
                            loader: loader,
                            minimumMemoryMB: minimumMemoryMB,
                            maximumMemoryMB: maximumMemoryMB,
                            iconName: defaultIcon
                        )
                        let succeeded = await onCreate(request)
                        isSubmitting = false
                        if succeeded {
                            dismiss()
                        }
                    }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(!canCreate)
            }
        }
        .padding(20)
        .frame(width: 500)
        .task {
            if availableVersions.isEmpty {
                await onRefreshVersions()
            }
            if let firstRelease = filteredVersions.first?.id,
               !filteredVersions.contains(where: { $0.id == gameVersion }) {
                gameVersion = firstRelease
            }
        }
    }

    private func applyPreset(minMB: Int, maxMB: Int) {
        minimumMemoryMB = minMB
        maximumMemoryMB = maxMB
    }

    private func versionLabel(for summary: VersionManifest.Summary) -> String {
        summary.type == .snapshot ? "\(summary.id) (Snapshot)" : summary.id
    }
}
