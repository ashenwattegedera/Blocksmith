import SwiftUI

/// Standard context menu actions shared across Library grid cards and list rows.
struct InstanceContextMenuModifier: ViewModifier {
    let onPlay: () -> Void
    let onInstall: () -> Void
    let onEdit: () -> Void
    let onClone: () -> Void
    let onExport: () -> Void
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

            Button(action: onClone) {
                Label("Clone Instance", systemImage: "plus.square.on.square")
            }

            Button(action: onExport) {
                Label("Export Archive…", systemImage: "square.and.arrow.up")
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
        onClone: @escaping () -> Void = {},
        onExport: @escaping () -> Void = {},
        onOpenFolder: @escaping () -> Void,
        onRequestDelete: @escaping () -> Void
    ) -> some View {
        modifier(
            InstanceContextMenuModifier(
                onPlay: onPlay,
                onInstall: onInstall,
                onEdit: onEdit,
                onClone: onClone,
                onExport: onExport,
                onOpenFolder: onOpenFolder,
                onRequestDelete: onRequestDelete
            )
        )
    }
}
