import Foundation
import Observation
import BlocksmithDomain
import BlocksmithApplication

/// Presentation state and intents for the Microsoft Accounts management screen.
@MainActor
@Observable
final class AccountsViewModel {
    private(set) var accounts: [MinecraftAccount] = []
    private(set) var activeAccountID: UUID?
    private(set) var isLoading = false
    private(set) var isSigningIn = false
    private(set) var refreshingAccountID: UUID?
    var errorMessage: String?
    var statusMessage: String?
    var accountPendingSignOut: MinecraftAccount?

    private let accountCoordinator: AccountCoordinating

    init(accountCoordinator: AccountCoordinating) {
        self.accountCoordinator = accountCoordinator
    }

    var isOAuthConfigured: Bool {
        accountCoordinator.isOAuthConfigured
    }

    var activeAccount: MinecraftAccount? {
        guard let activeAccountID else { return nil }
        return accounts.first { $0.id == activeAccountID }
    }

    var otherAccounts: [MinecraftAccount] {
        guard let activeID = activeAccount?.id else {
            return accounts
        }
        return accounts.filter { $0.id != activeID }
    }

    func loadAccounts() async {
        isLoading = true
        defer { isLoading = false }

        do {
            async let fetchedAccounts = accountCoordinator.listAccounts()
            async let fetchedActive = accountCoordinator.activeAccount()
            accounts = try await fetchedAccounts
            activeAccountID = try await fetchedActive?.id
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func signIn(
        authenticate: @MainActor (OAuthAuthorizationRequest) async throws -> URL
    ) async -> Bool {
        guard !isSigningIn else { return false }
        isSigningIn = true
        defer { isSigningIn = false }

        errorMessage = nil
        statusMessage = nil

        do {
            let request = try await accountCoordinator.beginSignIn()
            let callbackURL = try await authenticate(request)
            let signedInAccount = try await accountCoordinator.completeSignIn(
                callbackURL: callbackURL,
                request: request
            )
            accounts = try await accountCoordinator.listAccounts()
            activeAccountID = try await accountCoordinator.activeAccount()?.id ?? signedInAccount.id
            statusMessage = "Signed in as \(signedInAccount.username)."
            return true
        } catch AccountError.userCancelled, is CancellationError {
            return false
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func refreshAccount(_ account: MinecraftAccount) async -> Bool {
        guard refreshingAccountID == nil else { return false }
        refreshingAccountID = account.id
        defer { refreshingAccountID = nil }

        errorMessage = nil
        statusMessage = nil

        do {
            let refreshed = try await accountCoordinator.refreshAccount(id: account.id)
            accounts = try await accountCoordinator.listAccounts()
            activeAccountID = try await accountCoordinator.activeAccount()?.id
            statusMessage = "Refreshed session for \(refreshed.username)."
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func setActiveAccount(_ account: MinecraftAccount) async -> Bool {
        errorMessage = nil
        statusMessage = nil

        do {
            try await accountCoordinator.setActiveAccount(id: account.id)
            activeAccountID = account.id
            statusMessage = "Switched active account to \(account.username)."
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func signOut(_ account: MinecraftAccount) async -> Bool {
        errorMessage = nil
        statusMessage = nil

        do {
            try await accountCoordinator.signOut(id: account.id)
            accounts = try await accountCoordinator.listAccounts()
            activeAccountID = try await accountCoordinator.activeAccount()?.id
            accountPendingSignOut = nil
            statusMessage = "Signed out \(account.username)."
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
