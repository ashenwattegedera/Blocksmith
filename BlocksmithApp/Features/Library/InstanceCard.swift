import SwiftUI
import BlocksmithDomain

/// Native card representation of a single `MinecraftInstance`.
struct InstanceCard: View {
    let instance: MinecraftInstance
    var isSelected: Bool = false
    var isRunning: Bool = false
    let onPlay: () -> Void
    var onInstall: () -> Void = {}
    let onEdit: () -> Void
    var onClone: () -> Void = {}
    var onExport: () -> Void = {}
    let onOpenFolder: () -> Void
    let onRequestDelete: () -> Void

    var body: some View {
        SurfaceCard(isSelected: isSelected) {
            VStack(alignment: .leading, spacing: BlocksmithSpacing.sm) {
                HStack(alignment: .top) {
                    Image(systemName: instance.iconName ?? (instance.isModded ? "puzzlepiece.extension.fill" : "cube.fill"))
                        .font(.system(size: 26))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 44, height: 44)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: BlocksmithRadius.md))

                    Spacer()

                    if isRunning {
                        StatusBadge(text: "Running", tint: .green)
                    }

                    StatusBadge(
                        text: loaderBadgeText,
                        tint: instance.isModded ? .accentColor : .secondary
                    )
                }

                VStack(alignment: .leading, spacing: BlocksmithSpacing.xxs) {
                    Text(instance.name)
                        .font(.headline)
                        .lineLimit(1)

                    Text("Minecraft \(instance.gameVersion)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Divider()

                HStack {
                    Text("\(instance.maximumMemoryMB) MB RAM")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Spacer()

                    Button("Play", systemImage: "play.fill", action: onPlay)
                        .buttonStyle(.borderless)
                        .font(.caption.weight(.medium))
                }
            }
        }
        .instanceContextMenu(
            onPlay: onPlay,
            onInstall: onInstall,
            onEdit: onEdit,
            onClone: onClone,
            onExport: onExport,
            onOpenFolder: onOpenFolder,
            onRequestDelete: onRequestDelete
        )
    }

    private var loaderBadgeText: String {
        if let loader = instance.loader, loader.type != .vanilla {
            return "\(loader.type.displayName) \(loader.version)"
        }
        return "Vanilla"
    }
}
