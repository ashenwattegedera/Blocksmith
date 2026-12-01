import XCTest
@testable import BlocksmithApplication
@testable import BlocksmithDomain

final class AccountCoordinatorTests: XCTestCase {
    func testSignInDeduplicatesExistingMinecraftUUIDSwitchActiveAndSignOut() async throws {
        let now = Date(timeIntervalSince1970: 1_764_500_000)
        let repo = InMemoryAccountRepository()
        let tokens = InMemoryTokenStore()
        let firstID = UUID()
        let secondID = UUID()

        let authService = MockMinecraftAuthService(
            configuration: OAuthConfiguration(clientID: "client-1"),
            results: [
                AuthenticatedSession(
                    account: MinecraftAccount(
                        id: firstID,
                        minecraftUUID: "069a79f444e94726a5befca90e38aaf5",
                        username: "PlayerOne",
                        xuid: "xuid-1",
                        lastAuthenticatedAt: now,
                        tokenExpiresAt: now.addingTimeInterval(3600)
                    ),
                    tokens: AccountTokenBundle(
                        microsoftRefreshToken: "ms-ref-1",
                        minecraftAccessToken: "mc-tok-1",
                        minecraftTokenExpiresAt: now.addingTimeInterval(3600),
                        xuid: "xuid-1"
                    )
                ),
                // Re-authenticating same Minecraft UUID with a new transient ID preserves firstID.
                AuthenticatedSession(
                    account: MinecraftAccount(
                        id: UUID(),
                        minecraftUUID: "069A79F444E94726A5BEFCA90E38AAF5",
                        username: "PlayerOneRenamed",
                        xuid: "xuid-1",
                        lastAuthenticatedAt: now.addingTimeInterval(60),
                        tokenExpiresAt: now.addingTimeInterval(7200)
                    ),
                    tokens: AccountTokenBundle(
                        microsoftRefreshToken: "ms-ref-1b",
                        minecraftAccessToken: "mc-tok-1b",
                        minecraftTokenExpiresAt: now.addingTimeInterval(7200),
                        xuid: "xuid-1"
                    )
                ),
                AuthenticatedSession(
                    account: MinecraftAccount(
                        id: secondID,
                        minecraftUUID: "853c80ef3c3749fdaa49938b674adae6",
                        username: "PlayerTwo",
                        xuid: "xuid-2",
                        lastAuthenticatedAt: now.addingTimeInterval(120),
                        tokenExpiresAt: now.addingTimeInterval(7200)
                    ),
                    tokens: AccountTokenBundle(
                        microsoftRefreshToken: "ms-ref-2",
                        minecraftAccessToken: "mc-tok-2",
                        minecraftTokenExpiresAt: now.addingTimeInterval(7200),
                        xuid: "xuid-2"
                    )
                ),
            ]
        )

        let coordinator = AccountCoordinator(
            authService: authService,
            accountRepository: repo,
            tokenStore: tokens,
            logger: AuthTestSilentLogger(),
            now: { now }
        )

        let req1 = try await coordinator.beginSignIn()
        let acc1 = try await coordinator.completeSignIn(
            callbackURL: URL(string: "blocksmith://auth/callback?code=c1&state=\(req1.state)")!,
            request: req1
        )
        XCTAssertEqual(acc1.id, firstID)

        let req1b = try await coordinator.beginSignIn()
        let acc1b = try await coordinator.completeSignIn(
            callbackURL: URL(string: "blocksmith://auth/callback?code=c2&state=\(req1b.state)")!,
            request: req1b
        )
        XCTAssertEqual(acc1b.id, firstID)
        XCTAssertEqual(acc1b.username, "PlayerOneRenamed")

        let afterDedup = try await coordinator.listAccounts()
        XCTAssertEqual(afterDedup.count, 1)

        let req2 = try await coordinator.beginSignIn()
        _ = try await coordinator.completeSignIn(
            callbackURL: URL(string: "blocksmith://auth/callback?code=c3&state=\(req2.state)")!,
            request: req2
        )
        let activeAfterSecond = try await coordinator.activeAccount()
        XCTAssertEqual(activeAfterSecond?.id, secondID)

        try await coordinator.setActiveAccount(id: firstID)
        let activeSwitched = try await coordinator.activeAccount()
        XCTAssertEqual(activeSwitched?.id, firstID)

        try await coordinator.signOut(id: firstID)
        let tokensAfterSignOut = try await tokens.loadTokens(for: firstID)
        XCTAssertNil(tokensAfterSignOut)
        let remaining = try await coordinator.listAccounts()
        XCTAssertEqual(remaining.map(\.id), [secondID])
        let promotedActive = try await coordinator.activeAccount()
        XCTAssertEqual(promotedActive?.id, secondID)
    }

    func testActiveLaunchProfileAutoRefreshesWhenNearExpiryAndWiresIntoLaunchCoordinator() async throws {
        let now = Date(timeIntervalSince1970: 1_764_500_000)
        let accountID = UUID()
        let expiringSoon = now.addingTimeInterval(120) // within 300s leeway

        let repo = InMemoryAccountRepository(initial: AccountsStoreDocument(
            activeAccountID: accountID,
            accounts: [
                MinecraftAccount(
                    id: accountID,
                    minecraftUUID: "069a79f444e94726a5befca90e38aaf5",
                    username: "ActivePlayer",
                    xuid: "xuid-99",
                    lastAuthenticatedAt: now.addingTimeInterval(-86_000),
                    tokenExpiresAt: expiringSoon
                ),
            ]
        ))
        let tokens = InMemoryTokenStore(initial: [
            accountID: AccountTokenBundle(
                microsoftRefreshToken: "stale-refresh",
                minecraftAccessToken: "stale-mc-token",
                minecraftTokenExpiresAt: expiringSoon,
                xuid: "xuid-99"
            ),
        ])

        let authService = MockMinecraftAuthService(
            configuration: OAuthConfiguration(clientID: "client-abc"),
            refreshResult: AuthenticatedSession(
                account: MinecraftAccount(
                    id: accountID,
                    minecraftUUID: "069a79f444e94726a5befca90e38aaf5",
                    username: "ActivePlayer",
                    xuid: "xuid-99",
                    lastAuthenticatedAt: now,
                    tokenExpiresAt: now.addingTimeInterval(86_400)
                ),
                tokens: AccountTokenBundle(
                    microsoftRefreshToken: "fresh-refresh",
                    minecraftAccessToken: "fresh-mc-access-token",
                    minecraftTokenExpiresAt: now.addingTimeInterval(86_400),
                    xuid: "xuid-99"
                )
            )
        )

        let accountCoordinator = AccountCoordinator(
            authService: authService,
            accountRepository: repo,
            tokenStore: tokens,
            logger: AuthTestSilentLogger(),
            now: { now }
        )

        let profile = try await accountCoordinator.activeLaunchPlayerProfile()
        XCTAssertEqual(profile?.playerName, "ActivePlayer")
        XCTAssertEqual(profile?.uuid, "069a79f444e94726a5befca90e38aaf5")
        XCTAssertEqual(profile?.accessToken, "fresh-mc-access-token")
        XCTAssertEqual(profile?.userType, "msa")
        XCTAssertEqual(profile?.xuid, "xuid-99")
        let refreshCalls = await authService.refreshCount
        XCTAssertEqual(refreshCalls, 1)

        // Second call now sees valid non-expiring token and avoids unnecessary refresh.
        let cachedProfile = try await accountCoordinator.activeLaunchPlayerProfile()
        XCTAssertEqual(cachedProfile?.accessToken, "fresh-mc-access-token")
        let refreshCallsAfterCacheHit = await authService.refreshCount
        XCTAssertEqual(refreshCallsAfterCacheHit, 1)

        // Wire into LaunchCoordinator and verify arguments & redactedArguments.
        let instance = MinecraftInstance(name: "Auth Launch", gameVersion: "1.21.4")
        let processManager = RecordingAuthProcessManager()
        let launchCoordinator = LaunchCoordinator(
            instanceRepository: StubAuthInstanceRepository(initial: [instance]),
            settingsRepository: StubAuthSettingsRepository(),
            versionResolver: StubAuthVersionResolver(),
            javaResolver: StubAuthJavaResolver(),
            artifactPaths: StubAuthArtifactPaths(),
            launchFilesystem: StubAuthFilesystem(),
            processManager: processManager,
            activeAccountProvider: accountCoordinator,
            logger: AuthTestSilentLogger()
        )

        let stream = try await launchCoordinator.launch(instanceID: instance.id)
        for await _ in stream {}

        let maybeCommand = await processManager.lastCommand
        let command = try XCTUnwrap(maybeCommand)
        XCTAssertTrue(command.arguments.contains("ActivePlayer"))
        XCTAssertTrue(command.arguments.contains("069a79f444e94726a5befca90e38aaf5"))
        XCTAssertTrue(command.arguments.contains("fresh-mc-access-token"))
        XCTAssertTrue(command.arguments.contains("msa"))
        XCTAssertFalse(command.redactedArguments.contains("fresh-mc-access-token"))
        XCTAssertTrue(command.redactedArguments.contains("[REDACTED]"))
    }
}

private actor InMemoryAccountRepository: AccountRepository {
    private var document: AccountsStoreDocument

    init(initial: AccountsStoreDocument = .empty) {
        self.document = initial
    }

    func loadStore() async throws -> AccountsStoreDocument { document }
    func saveStore(_ document: AccountsStoreDocument) async throws { self.document = document }
}

private actor InMemoryTokenStore: TokenStoring {
    private var storage: [UUID: AccountTokenBundle]

    init(initial: [UUID: AccountTokenBundle] = [:]) {
        self.storage = initial
    }

    func saveTokens(_ tokens: AccountTokenBundle, for accountID: UUID) async throws {
        storage[accountID] = tokens
    }

    func loadTokens(for accountID: UUID) async throws -> AccountTokenBundle? {
        storage[accountID]
    }

    func deleteTokens(for accountID: UUID) async throws {
        storage.removeValue(forKey: accountID)
    }
}

private actor MockMinecraftAuthService: MinecraftAuthService {
    nonisolated let configuration: OAuthConfiguration
    private var results: [AuthenticatedSession]
    private var refreshResult: AuthenticatedSession?
    private(set) var refreshCount = 0
    private var sequence = 0

    init(
        configuration: OAuthConfiguration,
        results: [AuthenticatedSession] = [],
        refreshResult: AuthenticatedSession? = nil
    ) {
        self.configuration = configuration
        self.results = results
        self.refreshResult = refreshResult
    }

    nonisolated func makeAuthorizationRequest() throws -> OAuthAuthorizationRequest {
        let token = UUID().uuidString
        return OAuthAuthorizationRequest(
            authorizationURL: URL(string: "https://login.microsoftonline.com/consumers/oauth2/v2.0/authorize?state=\(token)")!,
            callbackURLScheme: "blocksmith",
            state: token,
            codeVerifier: "verifier-\(token)",
            codeChallenge: "challenge-\(token)"
        )
    }

    func exchangeAuthorizationCode(_ code: String, codeVerifier: String, existingAccountID: UUID?) async throws -> AuthenticatedSession {
        guard sequence < results.count else {
            throw AccountError.invalidResponse(stage: "MockAuthService", reason: "No queued session")
        }
        let session = results[sequence]
        sequence += 1
        return session
    }

    func refreshSession(refreshToken: String, existingAccountID: UUID) async throws -> AuthenticatedSession {
        refreshCount += 1
        guard let refreshResult else {
            throw AccountError.credentialsMissing(existingAccountID)
        }
        return refreshResult
    }
}

private struct AuthTestSilentLogger: AppLogging {
    func debug(_ message: String, category: LogCategory) {}
    func info(_ message: String, category: LogCategory) {}
    func warning(_ message: String, category: LogCategory) {}
    func error(_ message: String, category: LogCategory) {}
}

private actor RecordingAuthProcessManager: JavaProcessManaging {
    private(set) var lastCommand: LaunchCommand?

    func start(command: LaunchCommand, logDirectoryURL: URL, retainedLogFiles: Int) async throws -> AsyncStream<ProcessEvent> {
        lastCommand = command
        return AsyncStream { $0.finish() }
    }

    func terminate(instanceID: UUID, force: Bool) async throws {}
    func isRunning(instanceID: UUID) async -> Bool { false }
    func runningInstances() async -> [RunningProcessInfo] { [] }
}

private actor StubAuthInstanceRepository: InstanceRepository {
    private var instances: [UUID: MinecraftInstance]
    init(initial: [MinecraftInstance]) { self.instances = Dictionary(uniqueKeysWithValues: initial.map { ($0.id, $0) }) }
    func listInstances() async throws -> [MinecraftInstance] { Array(instances.values) }
    func loadInstance(id: UUID) async throws -> MinecraftInstance { instances[id]! }
    func saveInstance(_ instance: MinecraftInstance) async throws { instances[instance.id] = instance }
    func cloneInstance(sourceID: UUID, clonedInstance: MinecraftInstance) async throws {
        instances[clonedInstance.id] = clonedInstance
    }
    func deleteInstance(id: UUID) async throws { instances.removeValue(forKey: id) }
    nonisolated func gameDirectoryURL(for instance: MinecraftInstance) -> URL {
        URL(fileURLWithPath: "/tmp/store/instances/\(instance.id.uuidString)/minecraft", isDirectory: true)
    }
}

private actor StubAuthSettingsRepository: SettingsRepository {
    nonisolated var storageRootURL: URL { URL(fileURLWithPath: "/tmp/store", isDirectory: true) }
    func loadSettings() async throws -> LauncherSettings { .default }
    func saveSettings(_ settings: LauncherSettings) async throws {}
}

private struct StubAuthVersionResolver: MinecraftVersionResolving {
    private func makeVersion() -> ResolvedMinecraftVersion {
        let libCoord = try! MavenCoordinate(rawValue: "com.example:lib:1.0")
        let library = ResolvedLibrary(
            coordinate: libCoord,
            relativePath: "com/example/lib/1.0/lib-1.0.jar",
            downloadURL: URL(string: "https://example.test/lib-1.0.jar")!
        )
        return ResolvedMinecraftVersion(
            id: "1.21.4",
            inheritanceChain: ["1.21.4"],
            mainClass: "net.minecraft.client.main.Main",
            clientDownload: nil,
            assetIndex: nil,
            assetsID: "19",
            requiredJavaMajorVersion: 21,
            libraries: [library],
            jvmArguments: [.literal("-Djava.library.path=${natives_directory}"), .literal("-cp"), .literal("${classpath}")],
            gameArguments: [
                .literal("--username"), .literal("${auth_player_name}"),
                .literal("--uuid"), .literal("${auth_uuid}"),
                .literal("--accessToken"), .literal("${auth_access_token}"),
                .literal("--userType"), .literal("${user_type}"),
            ],
            legacyMinecraftArguments: nil,
            environment: .macOSAppleSilicon
        )
    }

    func listAvailableVersions(forceRefresh: Bool) async throws -> VersionManifest {
        VersionManifest(latest: VersionManifest.Latest(release: "1.21.4", snapshot: "1.21.4"), versions: [])
    }

    func resolveVersion(id: String, in environment: EvaluationEnvironment, forceRefresh: Bool) async throws -> ResolvedMinecraftVersion {
        makeVersion()
    }

    func resolveProfile(_ childMetadata: MinecraftVersionMetadata, in environment: EvaluationEnvironment, forceRefresh: Bool) async throws -> ResolvedMinecraftVersion {
        makeVersion()
    }

    func fetchAssetIndex(for resolved: ResolvedMinecraftVersion) async throws -> AssetIndex? {
        nil
    }
}

private struct StubAuthJavaResolver: JavaRuntimeResolving {
    func discoverRuntimes() async throws -> [JavaRuntime] { [] }
    func inspectRuntime(at executableURL: URL) async throws -> JavaRuntime {
        JavaRuntime(
            executableURL: URL(fileURLWithPath: "/Library/Java/temurin-21/Contents/Home/bin/java"),
            homeURL: URL(fileURLWithPath: "/Library/Java/temurin-21/Contents/Home"),
            versionString: "21.0.5",
            majorVersion: 21,
            vendor: "Eclipse Adoptium",
            architecture: .arm64
        )
    }
    func resolveRuntime(requiredMajorVersion: Int, overridePath: URL?) async throws -> JavaRuntime {
        try await inspectRuntime(at: URL(fileURLWithPath: "/Library/Java/temurin-21/Contents/Home/bin/java"))
    }
}

private struct StubAuthArtifactPaths: ArtifactPathResolving {
    func clientJARURL(versionID: String) -> URL { URL(fileURLWithPath: "/tmp/store/versions/\(versionID)/\(versionID).jar") }
    func assetObjectURL(relativeObjectPath: String) -> URL { URL(fileURLWithPath: "/tmp/store/assets/objects/\(relativeObjectPath)") }
    func libraryURL(relativePath: String) -> URL { URL(fileURLWithPath: "/tmp/store/libraries/\(relativePath)") }
    func instanceResolvedProfileURL(instanceID: UUID) -> URL { URL(fileURLWithPath: "/tmp/store/instances/\(instanceID.uuidString)/metadata/resolved_version.json") }
}

private struct StubAuthFilesystem: LaunchFilesystemPreparing {
    var assetsRootURL: URL { URL(fileURLWithPath: "/tmp/store/assets", isDirectory: true) }
    var librariesRootURL: URL { URL(fileURLWithPath: "/tmp/store/libraries", isDirectory: true) }
    func nativesDirectoryURL(for instanceID: UUID, versionID: String) -> URL { URL(fileURLWithPath: "/tmp/store/natives", isDirectory: true) }
    func instanceLogsDirectoryURL(for instanceID: UUID) -> URL { URL(fileURLWithPath: "/tmp/store/logs", isDirectory: true) }
    func prepareLaunchDirectories(gameDirectoryURL: URL, nativesDirectoryURL: URL, logsDirectoryURL: URL) async throws {}
    func fileExists(at url: URL) -> Bool { true }
}
