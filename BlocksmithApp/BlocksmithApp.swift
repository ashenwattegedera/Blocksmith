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

        Settings {
            SettingsView(viewModel: dependencies.makeSettingsViewModel())
        }
    }
}
