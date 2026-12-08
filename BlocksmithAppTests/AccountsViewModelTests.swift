import XCTest
@testable import Blocksmith
import BlocksmithDomain
import BlocksmithApplication

@MainActor
final class AccountsViewModelTests: XCTestCase {
    func testSignInSwitchRefreshAndSignOutLifecycle() async {
        let initialAccount = MinecraftAccount(
            id: UUID(),
            minecraftUUID: "069a79f444e94726a5befca90e38aaf5",
            username: "ExistingPlayer",
            tokenExpiresAt: Date().addingTimeInterval(3600)
        )
        let newAccount = MinecraftAccount(
            id: UUID(),
            minecraftUUID: "853c80ef3c3749fdaa49938b674adae6",
            username: "SignedInPlayer",
            tokenExpiresAt: Date().addingTimeInterval(7200)
        )

        let coordinator = MockAccountsCoordinator(
            accounts: [initialAccount],
            activeAccountID: initialAccount.id,
            nextSignedInAccount: newAccount
        )
        let viewModel = AccountsViewModel(accountCoordinator: coordinator)

        await viewModel.loadAccounts()
        XCTAssertEqual(viewModel.accounts.count, 1)
        XCTAssertEqual(viewModel.activeAccountID, initialAccount.id)

        let signedIn = await viewModel.signIn { request in
            URL(string: "blocksmith://auth/callback?code=auth-code&state=\(request.state)")!
        }
        XCTAssertTrue(signedIn)
        XCTAssertEqual(viewModel.accounts.count, 2)
        XCTAssertEqual(viewModel.activeAccountID, newAccount.id)
        XCTAssertEqual(viewModel.statusMessage, "Signed in as SignedInPlayer.")
        XCTAssertNil(viewModel.errorMessage)

        let switched = await viewModel.setActiveAccount(initialAccount)
        XCTAssertTrue(switched)
        XCTAssertEqual(viewModel.activeAccountID, initialAccount.id)

        let refreshed = await viewModel.refreshAccount(initialAccount)
        XCTAssertTrue(refreshed)
        XCTAssertEqual(viewModel.statusMessage, "Refreshed session for ExistingPlayer.")

        let signedOut = await viewModel.signOut(initialAccount)
        XCTAssertTrue(signedOut)
        XCTAssertEqual(viewModel.accounts.count, 1)
        XCTAssertEqual(viewModel.activeAccountID, newAccount.id)
    }

    func testUserCancelledSignInClearsSpinnerWithoutShowingError() async {
        let coordinator = MockAccountsCoordinator(
            accounts: [],
            activeAccountID: nil,
            nextSignedInAccount: MinecraftAccount(
                minecraftUUID: "069a79f444e94726a5befca90e38aaf5",
                username: "Unused",
                tokenExpiresAt: Date()
            )
        )
        let viewModel = AccountsViewModel(accountCoordinator: coordinator)

        let signedIn = await viewModel.signIn { _ in
            throw AccountError.userCancelled
        }
        XCTAssertFalse(signedIn)
        XCTAssertFalse(viewModel.isSigningIn)
        XCTAssertNil(viewModel.errorMessage)
    }

    func testHostBundleEmbedsMicrosoftOAuthConfiguration() {
        let config = OAuthConfiguration.fromEnvironment(
            [:],
            bundleInfo: Bundle.main.infoDictionary
        )
        XCTAssertTrue(config.isConfigured)
        XCTAssertEqual(config.clientID, "98b3610c-37f7-4760-810d-4438e299e53f")
        XCTAssertEqual(config.redirectURI.absoluteString, "blocksmith://auth/callback")
        XCTAssertEqual(config.callbackURLScheme, "blocksmith")
    }

    func testOtherAccountsExcludesActiveAndUpdatesWhenSwitching() async {
        let first = MinecraftAccount(
            id: UUID(),
            minecraftUUID: "069a79f444e94726a5befca90e38aaf5",
            username: "FirstPlayer",
            tokenExpiresAt: Date().addingTimeInterval(3600)
        )
        let second = MinecraftAccount(
            id: UUID(),
            minecraftUUID: "853c80ef3c3749fdaa49938b674adae6",
            username: "SecondPlayer",
            tokenExpiresAt: Date().addingTimeInterval(3600)
        )

        let singleCoordinator = MockAccountsCoordinator(
            accounts: [first],
            activeAccountID: first.id,
            nextSignedInAccount: second
        )
        let singleViewModel = AccountsViewModel(accountCoordinator: singleCoordinator)
        await singleViewModel.loadAccounts()
        XCTAssertTrue(singleViewModel.otherAccounts.isEmpty)

        let multiCoordinator = MockAccountsCoordinator(
            accounts: [first, second],
            activeAccountID: first.id,
            nextSignedInAccount: second
        )
        let multiViewModel = AccountsViewModel(accountCoordinator: multiCoordinator)
        await multiViewModel.loadAccounts()
        XCTAssertEqual(multiViewModel.otherAccounts.map(\.id), [second.id])

        _ = await multiViewModel.setActiveAccount(second)
        XCTAssertEqual(multiViewModel.otherAccounts.map(\.id), [first.id])
    }

    func testAvatarInitialsFormatting() {
        XCTAssertEqual(AccountAvatarView.initials(for: "Ashen_Wattegedera"), "AW")
        XCTAssertEqual(AccountAvatarView.initials(for: "BlockSmith"), "BS")
        XCTAssertEqual(AccountAvatarView.initials(for: "notch"), "NO")
        XCTAssertEqual(AccountAvatarView.initials(for: ""), "?")
    }

    func testSkinURLNormalizationUpgradesMojangHTTPToHTTPS() {
        let httpURL = URL(string: "http://textures.minecraft.net/texture/abc")!
        XCTAssertEqual(
            MinecraftSkinFaceLoader.normalizedSkinURL(from: httpURL).absoluteString,
            "https://textures.minecraft.net/texture/abc"
        )

        let httpsURL = URL(string: "https://textures.minecraft.net/texture/abc")!
        XCTAssertEqual(
            MinecraftSkinFaceLoader.normalizedSkinURL(from: httpsURL).absoluteString,
            "https://textures.minecraft.net/texture/abc"
        )
    }
}

private actor MockAccountsCoordinator: AccountCoordinating {
    nonisolated let isOAuthConfigured: Bool = true
    private var accounts: [MinecraftAccount]
    private var activeAccountID: UUID?
    private let nextSignedInAccount: MinecraftAccount

    init(
        accounts: [MinecraftAccount],
        activeAccountID: UUID?,
        nextSignedInAccount: MinecraftAccount
    ) {
        self.accounts = accounts
        self.activeAccountID = activeAccountID
        self.nextSignedInAccount = nextSignedInAccount
    }

    func listAccounts() async throws -> [MinecraftAccount] {
        accounts
    }

    func activeAccount() async throws -> MinecraftAccount? {
        guard let activeAccountID else { return nil }
        return accounts.first { $0.id == activeAccountID }
    }

    func beginSignIn() async throws -> OAuthAuthorizationRequest {
        OAuthAuthorizationRequest(
            authorizationURL: URL(string: "https://login.microsoftonline.com/consumers/oauth2/v2.0/authorize?state=mock-state")!,
            callbackURLScheme: "blocksmith",
            state: "mock-state",
            codeVerifier: "mock-verifier",
            codeChallenge: "mock-challenge"
        )
    }

    func completeSignIn(callbackURL: URL, request: OAuthAuthorizationRequest) async throws -> MinecraftAccount {
        _ = try OAuthAuthorizationRequest.validateCallbackURL(callbackURL, expectedState: request.state)
        accounts.append(nextSignedInAccount)
        activeAccountID = nextSignedInAccount.id
        return nextSignedInAccount
    }

    func refreshAccount(id: UUID) async throws -> MinecraftAccount {
        guard let account = accounts.first(where: { $0.id == id }) else {
            throw AccountError.accountNotFound(id)
        }
        return account
    }

    func setActiveAccount(id: UUID) async throws {
        guard accounts.contains(where: { $0.id == id }) else {
            throw AccountError.accountNotFound(id)
        }
        activeAccountID = id
    }

    func signOut(id: UUID) async throws {
        accounts.removeAll { $0.id == id }
        if activeAccountID == id {
            activeAccountID = accounts.first?.id
        }
    }

    func activeLaunchPlayerProfile() async throws -> LaunchPlayerProfile? {
        nil
    }
}
