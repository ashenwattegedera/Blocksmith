import SwiftUI

/// Spacing scale following Apple macOS layout conventions.
enum BlocksmithSpacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let sm: CGFloat = 12
    static let md: CGFloat = 16
    static let lg: CGFloat = 20
    static let xl: CGFloat = 28
}

/// Corner radius tokens for cards, badges, and icon containers.
enum BlocksmithRadius {
    static let sm: CGFloat = 6
    static let md: CGFloat = 10
    static let lg: CGFloat = 12
}

/// Curated SF Symbols offered when customizing a Minecraft instance icon.
enum BlocksmithIcons {
    static let instancePresets: [String] = [
        "cube.fill",
        "puzzlepiece.extension.fill",
        "hammer.fill",
        "flame.fill",
        "sparkles",
        "leaf.fill",
        "bolt.fill",
        "globe.americas.fill",
        "shield.fill",
        "shippingbox.fill",
    ]
}
