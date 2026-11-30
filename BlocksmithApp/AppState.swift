import Foundation
import Observation

/// Top-level navigation destinations in the persistent macOS sidebar.
enum SidebarSection: String, Hashable, CaseIterable, Identifiable {
    case libraryAll
    case libraryVanilla
    case libraryModded
    case libraryModpacks
    case downloads
    case console
    case accounts
    case mods

    var id: String { rawValue }

    var title: String {
        switch self {
        case .libraryAll: "All Instances"
        case .libraryVanilla: "Vanilla"
        case .libraryModded: "Modded"
        case .libraryModpacks: "Modpacks"
        case .downloads: "Downloads"
        case .console: "Console"
        case .accounts: "Accounts"
        case .mods: "Mods"
        }
    }

    var systemImage: String {
        switch self {
        case .libraryAll: "square.grid.2x2"
        case .libraryVanilla: "cube"
        case .libraryModded: "puzzlepiece.extension"
        case .libraryModpacks: "shippingbox"
        case .downloads: "arrow.down.circle"
        case .console: "terminal"
        case .accounts: "person.crop.circle"
        case .mods: "wand.and.stars"
        }
    }

    var isLibraryCategory: Bool {
        switch self {
        case .libraryAll, .libraryVanilla, .libraryModded, .libraryModpacks:
            true
        case .downloads, .console, .accounts, .mods:
            false
        }
    }

    static var librarySections: [SidebarSection] {
        [.libraryAll, .libraryVanilla, .libraryModded, .libraryModpacks]
    }

    static var workspaceSections: [SidebarSection] {
        [.downloads, .console, .accounts, .mods]
    }
}

/// Shared UI navigation state across the main launcher window.
@MainActor
@Observable
final class AppState {
    var selectedSection: SidebarSection? = .libraryAll
}
