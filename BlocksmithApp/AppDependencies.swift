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
    let launchCoordinator: LaunchCoordinating
    let accountCoordinator: AccountCoordinating
    let modLoaderCoordinator: ModLoaderCoordinating
    let modCoordinator: ModCoordinating
    let modpackCoordinator: ModpackCoordinating
    let fileOpener: FileSystemOpening
    let logger: AppLogging

    init(storagePaths: StoragePaths = .defaultApplicationSupport()) {
        let logger = OSLogLogger()
        let instanceRepository = FileInstanceRepository(paths: storagePaths)
        let settingsRepository = FileSettingsRepository(paths: storagePaths)
        let accountRepository = FileAccountRepository(paths: storagePaths)
        let tokenStore = KeychainTokenStore()
        let httpClient = URLSessionHTTPClient()
        let authClient = MicrosoftAuthClient(
            httpClient: httpClient,
            configuration: .fromEnvironment(),
            logger: logger
        )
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
        let javaResolver = JavaRuntimeDetector(logger: logger)
        let processManager = JavaProcessManager(logger: logger)
        let instanceArchiver = LocalInstanceArchiver(paths: storagePaths, logger: logger)
        let fileOpener = MacOSFileSystemOpener()

        let accountCoordinator = AccountCoordinator(
            authService: authClient,
            accountRepository: accountRepository,
            tokenStore: tokenStore,
            logger: logger
        )
        let loaderRegistry = ModLoaderRegistry(installers: [
            VanillaInstaller(),
            FabricInstaller(httpClient: httpClient, logger: logger),
            QuiltInstaller(httpClient: httpClient, logger: logger),
            ForgeInstaller(httpClient: httpClient, javaResolver: javaResolver, logger: logger),
            NeoForgeInstaller(httpClient: httpClient, javaResolver: javaResolver, logger: logger),
        ])
        let modLoaderCoordinator = ModLoaderCoordinator(
            registry: loaderRegistry,
            logger: logger
        )
        let modProviderRegistry = ModProviderRegistry(providers: [
            ModrinthAPIClient(httpClient: httpClient, logger: logger),
            CurseForgeAPIClient(httpClient: httpClient, configuration: .fromEnvironment(), logger: logger),
        ])
        let contentRepository = FileInstanceContentRepository(paths: storagePaths)
        let modCoordinator = ModCoordinator(
            providerRegistry: modProviderRegistry,
            contentRepository: contentRepository,
            downloader: downloader,
            logger: logger
        )
        let curseForgeModpackProvider = CurseForgeModpackProvider(
            httpClient: httpClient,
            downloader: downloader,
            paths: storagePaths,
            configuration: .fromEnvironment(),
            logger: logger
        )
        let modpackProviderRegistry = ModpackProviderRegistry(providers: [
            ModrinthModpackProvider(
                httpClient: httpClient,
                downloader: downloader,
                paths: storagePaths,
                logger: logger
            ),
            curseForgeModpackProvider,
            LocalArchiveModpackProvider(),
            PrismMultiMCModpackProvider(),
        ])
        let modpackArchiveProcessor = ModpackArchiveProcessor(paths: storagePaths, logger: logger)
        let modpackCoordinator = ModpackCoordinator(
            providerRegistry: modpackProviderRegistry,
            archiveHandler: modpackArchiveProcessor,
            curseForgeFileResolver: curseForgeModpackProvider,
            instanceRepository: instanceRepository,
            settingsRepository: settingsRepository,
            contentRepository: contentRepository,
            downloader: downloader,
            instanceArchiver: instanceArchiver,
            runningProcessChecker: processManager,
            logger: logger
        )

        self.logger = logger
        self.fileOpener = fileOpener
        self.accountCoordinator = accountCoordinator
        self.modLoaderCoordinator = modLoaderCoordinator
        self.modCoordinator = modCoordinator
        self.modpackCoordinator = modpackCoordinator
        self.instanceCoordinator = InstanceCoordinator(
            repository: instanceRepository,
            settingsRepository: settingsRepository,
            runningProcessChecker: processManager,
            archiver: instanceArchiver,
            versionResolver: versionResolver,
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
            loaderRegistry: loaderRegistry,
            logger: logger
        )
        self.launchCoordinator = LaunchCoordinator(
            instanceRepository: instanceRepository,
            settingsRepository: settingsRepository,
            versionResolver: versionResolver,
            javaResolver: javaResolver,
            artifactPaths: storageMaintenance,
            launchFilesystem: storageMaintenance,
            processManager: processManager,
            activeAccountProvider: accountCoordinator,
            logger: logger
        )
    }

    func makeLibraryViewModel() -> LibraryViewModel {
        LibraryViewModel(
            instanceCoordinator: instanceCoordinator,
            launchCoordinator: launchCoordinator,
            settingsCoordinator: settingsCoordinator,
            modLoaderCoordinator: modLoaderCoordinator,
            modCoordinator: modCoordinator,
            modpackCoordinator: modpackCoordinator,
            fileOpener: fileOpener
        )
    }

    func makeInstanceEditorViewModel(
        for instance: MinecraftInstance,
        onSaved: @escaping @MainActor () async -> Void = {}
    ) -> InstanceEditorViewModel {
        InstanceEditorViewModel(
            instance: instance,
            instanceCoordinator: instanceCoordinator,
            launchCoordinator: launchCoordinator,
            modLoaderCoordinator: modLoaderCoordinator,
            modCoordinator: modCoordinator,
            fileOpener: fileOpener,
            onSaved: onSaved
        )
    }

    func makeSettingsViewModel() -> SettingsViewModel {
        SettingsViewModel(
            settingsCoordinator: settingsCoordinator,
            launchCoordinator: launchCoordinator,
            fileOpener: fileOpener
        )
    }

    func makeDownloadsViewModel() -> DownloadsViewModel {
        DownloadsViewModel(installationCoordinator: installationCoordinator)
    }

    func makeConsoleViewModel() -> ConsoleViewModel {
        ConsoleViewModel(
            launchCoordinator: launchCoordinator,
            fileOpener: fileOpener
        )
    }

    func makeAccountsViewModel() -> AccountsViewModel {
        AccountsViewModel(accountCoordinator: accountCoordinator)
    }

    func makeModsViewModel() -> ModsViewModel {
        ModsViewModel(
            instanceCoordinator: instanceCoordinator,
            modCoordinator: modCoordinator
        )
    }
}
