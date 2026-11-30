import SwiftUI

/// Standard context menu actions shared across Library grid cards and list rows.
struct InstanceContextMenuModifier: ViewModifier {
    let onPlay: () -> Void
    let onInstall: () -> Void
    let onEdit: () -> Void
    let onOpenFolder: () -> Void
    let onRequestDelete: () -> Void

    func body(content: Content) -> some View {
        content.contextMenu {
            Button(action: onPlay) {
                Label("Play", systemImage: "play.fill")
            }

            Button(action: onInstall) {
                Label("Install / Verify Files", systemImage: "arrow.down.circle")
            }

            Button(action: onEdit) {
                Label("Edit Instance…", systemImage: "slider.horizontal.3")
            }

            Button(action: onOpenFolder) {
                Label("Open Game Folder", systemImage: "folder")
            }

            Divider()

            Button(role: .destructive, action: onRequestDelete) {
                Label("Delete Instance…", systemImage: "trash")
            }
        }
    }
}

extension View {
    func instanceContextMenu(
        onPlay: @escaping () -> Void,
        onInstall: @escaping () -> Void = {},
        onEdit: @escaping () -> Void,
        onOpenFolder: @escaping () -> Void,
        onRequestDelete: @escaping () -> Void
    ) -> some View {
        modifier(
            InstanceContextMenuModifier(
                onPlay: onPlay,
                onInstall: onInstall,
                onEdit: onEdit,
                onOpenFolder: onOpenFolder,
                onRequestDelete: onRequestDelete
            )
        )
    }
}
