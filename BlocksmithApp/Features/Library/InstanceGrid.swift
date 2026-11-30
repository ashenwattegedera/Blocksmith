import SwiftUI
import BlocksmithDomain

/// Adaptive grid layout for displaying Library instances.
struct InstanceGrid: View {
    let instances: [MinecraftInstance]
    @Binding var selectedInstanceID: UUID?
    var runningInstanceIDs: Set<UUID> = []
    let onPlay: (MinecraftInstance) -> Void
    var onInstall: (MinecraftInstance) -> Void = { _ in }
    let onEdit: (MinecraftInstance) -> Void
    var onClone: (MinecraftInstance) -> Void = { _ in }
    var onExport: (MinecraftInstance) -> Void = { _ in }
    let onOpenFolder: (MinecraftInstance) -> Void
    let onRequestDelete: (MinecraftInstance) -> Void

    private let columns = [
        GridItem(.adaptive(minimum: 220, maximum: 280), spacing: BlocksmithSpacing.md),
    ]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: BlocksmithSpacing.md) {
                ForEach(instances) { instance in
                    InstanceCard(
                        instance: instance,
                        isSelected: selectedInstanceID == instance.id,
                        isRunning: runningInstanceIDs.contains(instance.id),
                        onPlay: { onPlay(instance) },
                        onInstall: { onInstall(instance) },
                        onEdit: { onEdit(instance) },
                        onClone: { onClone(instance) },
                        onExport: { onExport(instance) },
                        onOpenFolder: { onOpenFolder(instance) },
                        onRequestDelete: { onRequestDelete(instance) }
                    )
                    .contentShape(RoundedRectangle(cornerRadius: BlocksmithRadius.lg))
                    .onTapGesture(count: 2) {
                        selectedInstanceID = instance.id
                        onEdit(instance)
                    }
                    .onTapGesture {
                        selectedInstanceID = instance.id
                    }
                }
            }
            .padding(BlocksmithSpacing.lg)
        }
    }
}
