import SwiftUI
import BlocksmithDomain

/// Compact list layout for scanning many Minecraft instances quickly.
struct InstanceList: View {
    let instances: [MinecraftInstance]
    @Binding var selectedInstanceID: UUID?
    var runningInstanceIDs: Set<UUID> = []
    var updateAvailableInstanceIDs: Set<UUID> = []
    let onPlay: (MinecraftInstance) -> Void
    var onInstall: (MinecraftInstance) -> Void = { _ in }
    let onEdit: (MinecraftInstance) -> Void
    var onClone: (MinecraftInstance) -> Void = { _ in }
    var onExport: (MinecraftInstance) -> Void = { _ in }
    var onExportMrpack: (MinecraftInstance) -> Void = { _ in }
    var onCheckModpackUpdate: (MinecraftInstance) -> Void = { _ in }
    var onUpdateModpack: (MinecraftInstance) -> Void = { _ in }
    let onOpenFolder: (MinecraftInstance) -> Void
    let onRequestDelete: (MinecraftInstance) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(spacing: BlocksmithSpacing.xs) {
                ForEach(instances) { instance in
                    SurfaceCard(isSelected: selectedInstanceID == instance.id) {
                        HStack(spacing: BlocksmithSpacing.sm) {
                            Image(systemName: instance.iconName ?? (instance.isModded ? "puzzlepiece.extension.fill" : "cube.fill"))
                                .font(.system(size: 20))
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 36, height: 36)
                                .background(.quaternary, in: RoundedRectangle(cornerRadius: BlocksmithRadius.sm))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(instance.name)
                                    .font(.headline)
                                    .lineLimit(1)

                                Text("Minecraft \(instance.gameVersion) · \(instance.minimumMemoryMB)–\(instance.maximumMemoryMB) MB")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            if runningInstanceIDs.contains(instance.id) {
                                StatusBadge(text: "Running", tint: .green)
                            } else if updateAvailableInstanceIDs.contains(instance.id) {
                                StatusBadge(text: "Update", tint: .orange)
                            } else if instance.isModpack {
                                StatusBadge(text: "Modpack", tint: .purple)
                            }

                            StatusBadge(
                                text: loaderBadgeText(for: instance),
                                tint: instance.isModded ? .accentColor : .secondary
                            )

                            HStack(spacing: BlocksmithSpacing.xs) {
                                Button {
                                    onPlay(instance)
                                } label: {
                                    Image(systemName: "play.fill")
                                }
                                .buttonStyle(.borderless)
                                .help("Play \(instance.name)")

                                Button {
                                    onEdit(instance)
                                } label: {
                                    Image(systemName: "slider.horizontal.3")
                                }
                                .buttonStyle(.borderless)
                                .help("Edit \(instance.name)")
                            }
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: BlocksmithRadius.lg))
                    .onTapGesture(count: 2) {
                        selectedInstanceID = instance.id
                        onEdit(instance)
                    }
                    .onTapGesture {
                        selectedInstanceID = instance.id
                    }
                    .instanceContextMenu(
                        onPlay: { onPlay(instance) },
                        onInstall: { onInstall(instance) },
                        onEdit: { onEdit(instance) },
                        onClone: { onClone(instance) },
                        onExport: { onExport(instance) },
                        onExportMrpack: { onExportMrpack(instance) },
                        isModpack: instance.isModpack,
                        hasAvailableUpdate: updateAvailableInstanceIDs.contains(instance.id),
                        onCheckModpackUpdate: { onCheckModpackUpdate(instance) },
                        onUpdateModpack: { onUpdateModpack(instance) },
                        onOpenFolder: { onOpenFolder(instance) },
                        onRequestDelete: { onRequestDelete(instance) }
                    )
                }
            }
            .padding(BlocksmithSpacing.lg)
        }
    }

    private func loaderBadgeText(for instance: MinecraftInstance) -> String {
        if let loader = instance.loader, loader.type != .vanilla {
            return "\(loader.type.displayName) \(loader.version)"
        }
        return "Vanilla"
    }
}
