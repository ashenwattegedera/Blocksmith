import SwiftUI
import BlocksmithDomain

/// Adaptive grid layout for displaying Library instances.
struct InstanceGrid: View {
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
                        hasAvailableUpdate: updateAvailableInstanceIDs.contains(instance.id),
                        onPlay: { onPlay(instance) },
                        onInstall: { onInstall(instance) },
                        onEdit: { onEdit(instance) },
                        onClone: { onClone(instance) },
                        onExport: { onExport(instance) },
                        onExportMrpack: { onExportMrpack(instance) },
                        onCheckModpackUpdate: { onCheckModpackUpdate(instance) },
                        onUpdateModpack: { onUpdateModpack(instance) },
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
