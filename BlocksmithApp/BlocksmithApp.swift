import SwiftUI

@main
struct BlocksmithApp: App {
    private let dependencies = AppDependencies()
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            RootView(dependencies: dependencies, appState: appState)
        }
        .defaultSize(width: 1100, height: 720)
        .commands {
            CommandMenu("Navigation") {
                Button("All Instances") {
                    appState.selectedSection = .libraryAll
                }
                .keyboardShortcut("1", modifiers: .command)

                Button("Vanilla Instances") {
                    appState.selectedSection = .libraryVanilla
                }
                .keyboardShortcut("2", modifiers: .command)

                Button("Modded Instances") {
                    appState.selectedSection = .libraryModded
                }
                .keyboardShortcut("3", modifiers: .command)

                Divider()

                Button("Downloads") {
                    appState.selectedSection = .downloads
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])

                Button("Console") {
                    appState.selectedSection = .console
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])

                Button("Accounts") {
                    appState.selectedSection = .accounts
                }
                .keyboardShortcut("a", modifiers: [.command, .shift])

                Button("Mods") {
                    appState.selectedSection = .mods
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
            }
        }

        Settings {
            SettingsView(viewModel: dependencies.makeSettingsViewModel())
        }
    }
}
