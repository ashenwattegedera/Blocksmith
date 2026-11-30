import SwiftUI
import BlocksmithDomain

/// Native card representation of a single `MinecraftInstance`.
struct InstanceCard: View {
    let instance: MinecraftInstance
    let onRequestDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Image(systemName: instance.iconName ?? (instance.isModded ? "puzzlepiece.extension.fill" : "cube.fill"))
                    .font(.system(size: 28))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 44, height: 44)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))

                Spacer()

                Text(loaderBadgeText)
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.thinMaterial, in: Capsule())
            }

            VStack(alignment: .leading, spacing: 4) {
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

                Text("Ready")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(.separator, lineWidth: 1)
        )
        .contextMenu {
            Button(role: .destructive, action: onRequestDelete) {
                Label("Delete Instance", systemImage: "trash")
            }
        }
    }

    private var loaderBadgeText: String {
        if let loader = instance.loader, loader.type != .vanilla {
            return "\(loader.type.displayName) \(loader.version)"
        }
        return "Vanilla"
    }
}
