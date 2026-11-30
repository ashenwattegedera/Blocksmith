import SwiftUI

/// Native macOS card surface with subtle border and optional selection highlight.
struct SurfaceCard<Content: View>: View {
    var isSelected: Bool = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(BlocksmithSpacing.md - 2)
            .background(.background, in: RoundedRectangle(cornerRadius: BlocksmithRadius.lg))
            .overlay(
                RoundedRectangle(cornerRadius: BlocksmithRadius.lg)
                    .strokeBorder(
                        isSelected ? Color.accentColor : Color.secondary.opacity(0.22),
                        lineWidth: isSelected ? 2 : 1
                    )
            )
            .shadow(color: isSelected ? Color.accentColor.opacity(0.12) : .clear, radius: 6, y: 2)
    }
}
