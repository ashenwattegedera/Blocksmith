import Foundation
import BlocksmithDomain
import BlocksmithApplication
import BlocksmithInfrastructure

/// Application composition root wiring concrete infrastructure into application coordinators.
///
/// This is the only file in `BlocksmithApp` permitted to import `BlocksmithInfrastructure`.
@MainActor
final class AppDependencies {
    let instanceCoordinator: InstanceCoordinating
    let settingsCoordinator: SettingsCoordinating
    let logger: AppLogging

    init(storagePaths: StoragePaths = .defaultApplicationSupport()) {
        let logger = OSLogLogger()
        let instanceRepository = FileInstanceRepository(paths: storagePaths)
        let settingsRepository = FileSettingsRepository(paths: storagePaths)

        self.logger = logger
        self.instanceCoordinator = InstanceCoordinator(
            repository: instanceRepository,
            settingsRepository: settingsRepository,
            logger: logger
        )
        self.settingsCoordinator = SettingsCoordinator(
            repository: settingsRepository,
            logger: logger
        )
    }

    func makeLibraryViewModel() -> LibraryViewModel {
        LibraryViewModel(instanceCoordinator: instanceCoordinator)
    }

    func makeInstanceEditorViewModel(
        for instance: MinecraftInstance,
        onSaved: @escaping @MainActor () async -> Void = {}
    ) -> InstanceEditorViewModel {
        InstanceEditorViewModel(
            instance: instance,
            instanceCoordinator: instanceCoordinator,
            onSaved: onSaved
        )
    }

    func makeSettingsViewModel() -> SettingsViewModel {
        SettingsViewModel(settingsCoordinator: settingsCoordinator)
    }

    func makeDownloadsViewModel() -> DownloadsViewModel {
        DownloadsViewModel()
    }

    func makeConsoleViewModel() -> ConsoleViewModel {
        ConsoleViewModel()
    }
}
