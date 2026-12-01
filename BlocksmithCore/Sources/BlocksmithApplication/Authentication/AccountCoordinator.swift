import Foundation
import BlocksmithDomain

/// Coordinates Microsoft OAuth + PKCE sign-in, Keychain token storage,
/// multi-account switching, and automatic pre-launch token refresh.
public actor AccountCoordinator: AccountCoordinating {
    private let authService: MinecraftAuthService
    private let accountRepository: AccountRepository
    private let tokenStore: TokenStoring
    private let logger: AppLogging
    private let now: @Sendable () -> Date
    private let refreshLeeway: TimeInterval

    public init(
        authService: MinecraftAuthService,
        accountRepository: AccountRepository,
        tokenStore: TokenStoring,
        logger: AppLogging,
        now: @escaping @Sendable () -> Date = { Date() },
        refreshLeeway: TimeInterval = 300
    ) {
        self.authService = authService
        self.accountRepository = accountRepository
        self.tokenStore = tokenStore
        self.logger = logger
        self.now = now
        self.refreshLeeway = refreshLeeway
    }

    nonisolated public var isOAuthConfigured: Bool {
        authService.configuration.isConfigured
    }

    public func listAccounts() async throws -> [MinecraftAccount] {
        try await accountRepository.loadStore().accounts
    }

    public func activeAccount() async throws -> MinecraftAccount? {
        let store = try await accountRepository.loadStore()
        guard let activeAccountID = store.activeAccountID else {
            return nil
        }
        return store.accounts.first { $0.id == activeAccountID }
    }

    public func beginSignIn() async throws -> OAuthAuthorizationRequest {
        try authService.makeAuthorizationRequest()
    }

    public func completeSignIn(
        callbackURL: URL,
        request: OAuthAuthorizationRequest
    ) async throws -> MinecraftAccount {
        let code = try OAuthAuthorizationRequest.validateCallbackURL(
            callbackURL,
            expectedState: request.state
        )

        var store = try await accountRepository.loadStore()
        let session = try await authService.exchangeAuthorizationCode(
            code,
            codeVerifier: request.codeVerifier,
            existingAccountID: nil
        )

        let existingIndex = store.accounts.firstIndex {
            $0.minecraftUUID.caseInsensitiveCompare(session.account.minecraftUUID) == .orderedSame
        }

        let canonicalAccount: MinecraftAccount
        if let existingIndex {
            let existingID = store.accounts[existingIndex].id
            canonicalAccount = MinecraftAccount(
                id: existingID,
                minecraftUUID: session.account.minecraftUUID,
                username: session.account.username,
                accountType: session.account.accountType,
                xuid: session.account.xuid,
                skinURL: session.account.skinURL,
                lastAuthenticatedAt: session.account.lastAuthenticatedAt,
                tokenExpiresAt: session.account.tokenExpiresAt
            )
            store.accounts[existingIndex] = canonicalAccount
        } else {
            canonicalAccount = session.account
            store.accounts.append(canonicalAccount)
        }

        try await tokenStore.saveTokens(session.tokens, for: canonicalAccount.id)
        store.activeAccountID = canonicalAccount.id
        try await accountRepository.saveStore(store)

        logger.info("Signed in Minecraft account \(canonicalAccount.id.uuidString).", category: .authentication)
        return canonicalAccount
    }

    public func refreshAccount(id: UUID) async throws -> MinecraftAccount {
        var store = try await accountRepository.loadStore()
        guard let accountIndex = store.accounts.firstIndex(where: { $0.id == id }) else {
            throw AccountError.accountNotFound(id)
        }

        guard let currentTokens = try await tokenStore.loadTokens(for: id) else {
            throw AccountError.credentialsMissing(id)
        }

        let refreshedSession = try await authService.refreshSession(
            refreshToken: currentTokens.microsoftRefreshToken,
            existingAccountID: id
        )

        try await tokenStore.saveTokens(refreshedSession.tokens, for: id)
        store.accounts[accountIndex] = refreshedSession.account
        try await accountRepository.saveStore(store)

        logger.info("Refreshed credentials for account \(id.uuidString).", category: .authentication)
        return refreshedSession.account
    }

    public func setActiveAccount(id: UUID) async throws {
        var store = try await accountRepository.loadStore()
        guard store.accounts.contains(where: { $0.id == id }) else {
            throw AccountError.accountNotFound(id)
        }

        store.activeAccountID = id
        try await accountRepository.saveStore(store)
        logger.info("Switched active account to \(id.uuidString).", category: .authentication)
    }

    public func signOut(id: UUID) async throws {
        var store = try await accountRepository.loadStore()
        guard let index = store.accounts.firstIndex(where: { $0.id == id }) else {
            throw AccountError.accountNotFound(id)
        }

        try await tokenStore.deleteTokens(for: id)
        store.accounts.remove(at: index)
        if store.activeAccountID == id {
            store.activeAccountID = store.accounts.first?.id
        }
        try await accountRepository.saveStore(store)
        logger.info("Signed out account \(id.uuidString).", category: .authentication)
    }

    public func activeLaunchPlayerProfile() async throws -> LaunchPlayerProfile? {
        let store = try await accountRepository.loadStore()
        guard let activeID = store.activeAccountID,
              let account = store.accounts.first(where: { $0.id == activeID })
        else {
            return nil
        }

        guard let tokens = try await tokenStore.loadTokens(for: account.id) else {
            throw AccountError.tokenRefreshRequired(account.id)
        }

        let currentDate = now()
        if tokens.minecraftTokenExpiresAt.timeIntervalSince(currentDate) <= refreshLeeway
            || account.needsRefresh(now: currentDate, leeway: refreshLeeway) {
            let refreshedAccount = try await refreshAccount(id: account.id)
            guard let refreshedTokens = try await tokenStore.loadTokens(for: refreshedAccount.id) else {
                throw AccountError.tokenRefreshRequired(refreshedAccount.id)
            }
            return LaunchPlayerProfile(
                playerName: refreshedAccount.username,
                uuid: refreshedAccount.minecraftUUID,
                accessToken: refreshedTokens.minecraftAccessToken,
                userType: "msa",
                xuid: refreshedTokens.xuid,
                clientID: authService.configuration.clientID
            )
        }

        return LaunchPlayerProfile(
            playerName: account.username,
            uuid: account.minecraftUUID,
            accessToken: tokens.minecraftAccessToken,
            userType: "msa",
            xuid: tokens.xuid,
            clientID: authService.configuration.clientID
        )
    }
}
