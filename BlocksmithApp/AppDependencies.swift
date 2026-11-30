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
    let installationCoordinator: InstallationCoordinating
    let logger: AppLogging

    init(storagePaths: StoragePaths = .defaultApplicationSupport()) {
        let logger = OSLogLogger()
        let instanceRepository = FileInstanceRepository(paths: storagePaths)
        let settingsRepository = FileSettingsRepository(paths: storagePaths)
        let httpClient = URLSessionHTTPClient()
        let mojangClient = MojangAPIClient(
            httpClient: httpClient,
            paths: storagePaths,
            logger: logger
        )
        let versionResolver = MinecraftVersionResolutionCoordinator(
            metadataProvider: mojangClient,
            logger: logger
        )
        let downloader = DownloadEngine(
            httpClient: httpClient,
            paths: storagePaths,
            logger: logger
        )
        let storageMaintenance = StorageMaintenance(
            paths: storagePaths,
            logger: logger
        )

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
        self.installationCoordinator = InstallationCoordinator(
            versionResolver: versionResolver,
            downloader: downloader,
            instanceRepository: instanceRepository,
            settingsRepository: settingsRepository,
            artifactPaths: storageMaintenance,
            stagingManager: storageMaintenance,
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
        DownloadsViewModel(installationCoordinator: installationCoordinator)
    }

    func makeConsoleViewModel() -> ConsoleViewModel {
        ConsoleViewModel()
    }
}
