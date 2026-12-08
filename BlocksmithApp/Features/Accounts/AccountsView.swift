import AuthenticationServices
import SwiftUI
import BlocksmithDomain

/// Native macOS view for signing in with Microsoft OAuth + PKCE, switching active accounts,
/// refreshing credentials, and signing out.
struct AccountsView: View {
    @Bindable var viewModel: AccountsViewModel
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: BlocksmithSpacing.lg) {
                if !viewModel.isOAuthConfigured {
                    oauthConfigurationNotice
                }

                if let errorMessage = viewModel.errorMessage {
                    messageBanner(
                        text: errorMessage,
                        systemImage: "exclamationmark.triangle.fill",
                        tint: .orange
                    ) {
                        viewModel.errorMessage = nil
                    }
                }

                if let statusMessage = viewModel.statusMessage {
                    messageBanner(
                        text: statusMessage,
                        systemImage: "checkmark.circle.fill",
                        tint: .green
                    ) {
                        viewModel.statusMessage = nil
                    }
                }

                if viewModel.isLoading && viewModel.accounts.isEmpty {
                    ProgressView("Loading accounts...")
                        .frame(maxWidth: .infinity, minHeight: 240)
                } else if viewModel.accounts.isEmpty {
                    emptyStateView
                } else {
                    accountsListSection
                }
            }
            .padding(BlocksmithSpacing.lg)
        }
        .navigationTitle("Accounts")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    Task { await viewModel.loadAccounts() }
                } label: {
                    Label("Reload", systemImage: "arrow.clockwise")
                }
                .disabled(viewModel.isLoading || viewModel.isSigningIn)

                Button {
                    triggerSignIn()
                } label: {
                    if viewModel.isSigningIn {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label("Sign in with Microsoft", systemImage: "person.badge.plus")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isSigningIn || !viewModel.isOAuthConfigured)
            }
        }
        .confirmationDialog(
            "Sign out account?",
            isPresented: signOutConfirmationBinding,
            presenting: viewModel.accountPendingSignOut
        ) { account in
            Button("Sign Out \"\(account.username)\"", role: .destructive) {
                Task { _ = await viewModel.signOut(account) }
            }
            Button("Cancel", role: .cancel) {
                viewModel.accountPendingSignOut = nil
            }
        } message: { account in
            Text("This removes \(account.username) and clears its saved Microsoft and Minecraft credentials from macOS Keychain.")
        }
        .task {
            await viewModel.loadAccounts()
        }
    }

    private var signOutConfirmationBinding: Binding<Bool> {
        Binding(
            get: { viewModel.accountPendingSignOut != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.accountPendingSignOut = nil
                }
            }
        )
    }

    private var oauthConfigurationNotice: some View {
        SurfaceCard {
            HStack(alignment: .top, spacing: BlocksmithSpacing.sm) {
                Image(systemName: "key.fill")
                    .font(.title3)
                    .foregroundStyle(.orange)

                VStack(alignment: .leading, spacing: BlocksmithSpacing.xxs) {
                    Text("Microsoft OAuth Client ID Not Configured")
                        .font(.headline)
                    Text("Set BLOCKSMITH_MICROSOFT_CLIENT_ID in the environment or BlocksmithMicrosoftClientID in Info.plist to enable live Microsoft sign-in.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }
        }
    }

    private var emptyStateView: some View {
        ContentUnavailableView {
            Label("No Accounts Signed In", systemImage: "person.crop.circle.badge.questionmark")
        } description: {
            Text("Sign in with a Microsoft account that owns Minecraft: Java Edition. Credentials are stored securely in macOS Keychain.")
        } actions: {
            Button("Sign in with Microsoft") {
                triggerSignIn()
            }
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.isSigningIn || !viewModel.isOAuthConfigured)
        }
        .frame(maxWidth: .infinity, minHeight: 280)
    }

    private var accountsListSection: some View {
        VStack(alignment: .leading, spacing: BlocksmithSpacing.sm) {
            HStack(alignment: .center, spacing: BlocksmithSpacing.md) {
                SectionHeader(
                    title: "Minecraft Accounts",
                    subtitle: "Credentials are stored exclusively in macOS Keychain; accounts.json holds profile metadata only."
                )

                Spacer()

                Button {
                    triggerSignIn()
                } label: {
                    if viewModel.isSigningIn {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label("Add Account", systemImage: "person.badge.plus")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isSigningIn || !viewModel.isOAuthConfigured)
                .fixedSize()
            }

            ForEach(viewModel.accounts) { account in
                accountRow(account)
            }
        }
    }

    private func accountRow(_ account: MinecraftAccount) -> some View {
        let isActive = viewModel.activeAccountID == account.id
        let isRefreshing = viewModel.refreshingAccountID == account.id

        return SurfaceCard(isSelected: isActive) {
            HStack(alignment: .center, spacing: BlocksmithSpacing.md) {
                Image(systemName: isActive ? "person.crop.circle.fill.badge.checkmark" : "person.crop.circle")
                    .font(.system(size: 30))
                    .foregroundStyle(isActive ? Color.accentColor : Color.secondary)

                VStack(alignment: .leading, spacing: BlocksmithSpacing.xxs) {
                    HStack(spacing: BlocksmithSpacing.xs) {
                        Text(account.username)
                            .font(.headline)

                        if isActive {
                            StatusBadge(text: "Active", systemImage: "checkmark.circle.fill", tint: .accentColor)
                        }

                        sessionStatusBadge(for: account)
                    }

                    Text("UUID: \(account.formattedMinecraftUUID)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)

                    Text("Last authenticated \(account.lastAuthenticatedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }

                Spacer()

                HStack(spacing: BlocksmithSpacing.xs) {
                    if !isActive {
                        Button("Set Active") {
                            Task { _ = await viewModel.setActiveAccount(account) }
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    Button {
                        Task { _ = await viewModel.refreshAccount(account) }
                    } label: {
                        if isRefreshing {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Label("Refresh", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    .disabled(isRefreshing || viewModel.refreshingAccountID != nil || !viewModel.isOAuthConfigured)

                    Button("Re-authenticate") {
                        triggerSignIn()
                    }
                    .disabled(viewModel.isSigningIn || !viewModel.isOAuthConfigured)

                    Button("Sign Out", role: .destructive) {
                        viewModel.accountPendingSignOut = account
                    }
                }
            }
        }
    }

    private func sessionStatusBadge(for account: MinecraftAccount) -> some View {
        if account.isTokenExpired() {
            return StatusBadge(text: "Expired", systemImage: "clock.badge.exclamationmark", tint: .orange)
        } else if account.needsRefresh() {
            return StatusBadge(text: "Expiring Soon", systemImage: "clock.arrow.circlepath", tint: .yellow)
        } else {
            return StatusBadge(text: "Session Valid", systemImage: "lock.shield.fill", tint: .green)
        }
    }

    private func messageBanner(
        text: String,
        systemImage: String,
        tint: Color,
        onDismiss: @escaping () -> Void
    ) -> some View {
        SurfaceCard {
            HStack(spacing: BlocksmithSpacing.xs) {
                Image(systemName: systemImage)
                    .foregroundStyle(tint)
                Text(text)
                    .font(.subheadline)
                Spacer()
                Button("Dismiss", action: onDismiss)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func triggerSignIn() {
        Task {
            _ = await viewModel.signIn { request in
                try await performWebAuthentication(request)
            }
        }
    }

    @MainActor
    private func performWebAuthentication(_ request: OAuthAuthorizationRequest) async throws -> URL {
        do {
            return try await webAuthenticationSession.authenticate(
                using: request.authorizationURL,
                callbackURLScheme: request.callbackURLScheme
            )
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            throw AccountError.userCancelled
        }
    }
}
