import AppKit
import AuthenticationServices
import ImageIO
import SwiftUI
import BlocksmithDomain

/// Loads and crops the 8×8 player head texture (with hat overlay) from Mojang skin sheets.
enum MinecraftSkinFaceLoader {
    @MainActor private static var cache: [URL: CGImage] = [:]

    nonisolated static func normalizedSkinURL(from url: URL) -> URL {
        guard url.scheme?.lowercased() == "http",
              url.host?.lowercased() == "textures.minecraft.net",
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url
        }
        components.scheme = "https"
        return components.url ?? url
    }

    nonisolated static func extractFaceCGImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        guard cgImage.width >= 64, cgImage.width % 64 == 0 else {
            return nil
        }

        let scale = cgImage.width / 64
        guard cgImage.height >= 32 * scale else {
            return nil
        }

        let faceSize = 8 * scale
        let faceRect = CGRect(x: 8 * scale, y: 8 * scale, width: faceSize, height: faceSize)
        let hatRect = CGRect(x: 40 * scale, y: 8 * scale, width: faceSize, height: faceSize)

        guard let baseFace = cgImage.cropping(to: faceRect),
              let context = CGContext(
                  data: nil,
                  width: faceSize,
                  height: faceSize,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }

        context.interpolationQuality = .none
        let canvasRect = CGRect(x: 0, y: 0, width: faceSize, height: faceSize)
        context.draw(baseFace, in: canvasRect)

        if let hatOverlay = cgImage.cropping(to: hatRect) {
            context.draw(hatOverlay, in: canvasRect)
        }

        return context.makeImage()
    }

    @MainActor static func loadFace(from url: URL) async -> CGImage? {
        let normalizedURL = normalizedSkinURL(from: url)
        if let cached = cache[normalizedURL] {
            return cached
        }

        do {
            let (data, response) = try await URLSession.shared.data(from: normalizedURL)
            if let httpResponse = response as? HTTPURLResponse,
               !(200..<300).contains(httpResponse.statusCode) {
                return nil
            }
            guard let face = extractFaceCGImage(from: data) else {
                return nil
            }
            cache[normalizedURL] = face
            return face
        } catch {
            return nil
        }
    }
}

/// Circular player avatar displaying the Minecraft skin face when available, or App Store-style initials.
struct AccountAvatarView: View {
    let account: MinecraftAccount?
    var size: CGFloat = 32
    var isHighlighted: Bool = false

    @State private var faceImage: CGImage?

    var body: some View {
        Group {
            if let account {
                accountAvatar(for: account)
                    .task(id: account.skinURL) {
                        faceImage = nil
                        guard let skinURL = account.skinURL else { return }
                        let loaded = await MinecraftSkinFaceLoader.loadFace(from: skinURL)
                        guard !Task.isCancelled else { return }
                        faceImage = loaded
                    }
            } else {
                Circle()
                    .fill(isHighlighted ? Color.white.opacity(0.22) : Color.secondary.opacity(0.18))
                    .overlay {
                        Image(systemName: "person.fill")
                            .font(.system(size: size * 0.44, weight: .medium))
                            .foregroundStyle(isHighlighted ? Color.white : Color.secondary)
                    }
                    .frame(width: size, height: size)
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func accountAvatar(for account: MinecraftAccount) -> some View {
        if let faceImage {
            Image(decorative: faceImage, scale: 1)
                .interpolation(.none)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
                .overlay(
                    Circle()
                        .strokeBorder(
                            isHighlighted ? Color.white.opacity(0.3) : Color.primary.opacity(0.14),
                            lineWidth: 1
                        )
                )
        } else {
            Circle()
                .fill(monogramFillStyle)
                .overlay {
                    Text(Self.initials(for: account.username))
                        .font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                }
                .overlay(
                    Circle()
                        .strokeBorder(Color.white.opacity(isHighlighted ? 0.28 : 0.14), lineWidth: 1)
                )
                .frame(width: size, height: size)
        }
    }

    private var monogramFillStyle: AnyShapeStyle {
        if isHighlighted {
            AnyShapeStyle(Color.white.opacity(0.24))
        } else {
            AnyShapeStyle(
                LinearGradient(
                    colors: [Color.secondary.opacity(0.55), Color.secondary.opacity(0.32)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
    }

    static func initials(for username: String) -> String {
        let trimmed = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "?" }

        let segments = trimmed
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }

        if segments.count >= 2 {
            let first = segments[0].prefix(1)
            let second = segments[1].prefix(1)
            return String(first + second).uppercased()
        }

        let word = segments.first ?? trimmed
        if let first = word.first,
           let interiorUpper = word.dropFirst().first(where: { $0.isUppercase }) {
            return String([first, interiorUpper]).uppercased()
        }

        return String(word.prefix(2)).uppercased()
    }
}

/// Native macOS view for signing in with Microsoft OAuth + PKCE, switching active accounts,
/// refreshing credentials, and signing out.
struct AccountsView: View {
    @Bindable var viewModel: AccountsViewModel
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var copiedAccountID: UUID?
    @State private var isHoveringAddAccount = false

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
                        .frame(maxWidth: .infinity, minHeight: 280)
                } else if viewModel.accounts.isEmpty {
                    emptyStateView
                } else {
                    accountsContent
                }
            }
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, BlocksmithSpacing.xl)
            .padding(.vertical, BlocksmithSpacing.lg)
        }
        .navigationTitle("Accounts")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    Task { await viewModel.loadAccounts() }
                } label: {
                    Label("Reload", systemImage: "arrow.clockwise")
                }
                .help("Reload accounts")
                .disabled(viewModel.isLoading || viewModel.isSigningIn)

                Button {
                    triggerSignIn()
                } label: {
                    if viewModel.isSigningIn {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label("Add Account", systemImage: "plus")
                    }
                }
                .help("Sign in with Microsoft")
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
        tintedBanner(tint: .orange) {
            Image(systemName: "key.fill")
                .font(.title3)
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 2) {
                Text("Microsoft OAuth Client ID Not Configured")
                    .font(.headline)
                Text("Set BLOCKSMITH_MICROSOFT_CLIENT_ID in the environment or BlocksmithMicrosoftClientID in Info.plist to enable live Microsoft sign-in.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
        }
    }

    private var emptyStateView: some View {
        groupedCard {
            VStack(spacing: BlocksmithSpacing.md) {
                AccountAvatarView(account: nil, size: 64)

                VStack(spacing: BlocksmithSpacing.xs) {
                    Text("Sign in to Blocksmith")
                        .font(.title3.weight(.semibold))

                    Text("Sign in with a Microsoft account that owns Minecraft: Java Edition to launch instances.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 380)
                }

                Button {
                    triggerSignIn()
                } label: {
                    if viewModel.isSigningIn {
                        HStack(spacing: BlocksmithSpacing.xs) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Signing in...")
                        }
                    } else {
                        Text("Sign in with Microsoft")
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(viewModel.isSigningIn || !viewModel.isOAuthConfigured)

                Label("Sign-in tokens are encrypted and stored in macOS Keychain.", systemImage: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, BlocksmithSpacing.xl)
            .padding(.vertical, BlocksmithSpacing.xl)
        }
    }

    private var accountsContent: some View {
        VStack(alignment: .leading, spacing: BlocksmithSpacing.lg) {
            if let active = viewModel.activeAccount {
                activeAccountHeroCard(active)
            }

            if !viewModel.otherAccounts.isEmpty {
                otherAccountsSection
            }

            addAccountGroupedRow

            HStack(spacing: 6) {
                Image(systemName: "lock.fill")
                Text("Sign-in tokens are encrypted and stored in macOS Keychain.")
            }
            .font(.caption)
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 4)
        }
    }

    private func activeAccountHeroCard(_ account: MinecraftAccount) -> some View {
        let isRefreshing = viewModel.refreshingAccountID == account.id
        let isCopied = copiedAccountID == account.id

        return groupedCard {
            VStack(spacing: 0) {
                HStack(spacing: BlocksmithSpacing.md) {
                    AccountAvatarView(account: account, size: 56)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: BlocksmithSpacing.xs) {
                            Text(account.username)
                                .font(.title2.weight(.semibold))
                                .lineLimit(1)

                            StatusBadge(text: "Active", tint: .accentColor)
                        }

                        HStack(spacing: 6) {
                            Text("Microsoft Account")
                            Text("·")
                            Circle()
                                .fill(sessionColor(for: account))
                                .frame(width: 7, height: 7)
                            Text(sessionShortLabel(for: account))
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 0)

                    if account.isTokenExpired() {
                        Button {
                            Task { _ = await viewModel.refreshAccount(account) }
                        } label: {
                            if isRefreshing {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Text("Refresh")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(isRefreshing || viewModel.refreshingAccountID != nil || !viewModel.isOAuthConfigured)
                    }
                }
                .padding(BlocksmithSpacing.md)

                insetDivider

                detailRow(label: "Minecraft UUID") {
                    HStack(spacing: BlocksmithSpacing.xs) {
                        Text(account.formattedMinecraftUUID)
                            .font(.callout.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .lineLimit(1)

                        Button {
                            copyUUID(for: account)
                        } label: {
                            Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(isCopied ? .green : .secondary)
                        }
                        .buttonStyle(.plain)
                        .help(isCopied ? "Copied" : "Copy UUID")
                    }
                }

                insetDivider

                detailRow(label: "Last Signed In") {
                    Text(account.lastAuthenticatedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                insetDivider

                detailRow(label: "Session") {
                    if account.isTokenExpired() {
                        Text("Expired")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.orange)
                    } else {
                        Text("Valid until \(account.tokenExpiresAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }

                insetDivider

                HStack(spacing: BlocksmithSpacing.sm) {
                    Button {
                        Task { _ = await viewModel.refreshAccount(account) }
                    } label: {
                        if isRefreshing {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Refreshing...")
                            }
                        } else {
                            Text("Refresh Session")
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(isRefreshing || viewModel.refreshingAccountID != nil || !viewModel.isOAuthConfigured)

                    Button("Re-authenticate") {
                        triggerSignIn()
                    }
                    .buttonStyle(.bordered)
                    .disabled(viewModel.isSigningIn || !viewModel.isOAuthConfigured)

                    Spacer()

                    Button("Sign Out", role: .destructive) {
                        viewModel.accountPendingSignOut = account
                    }
                    .buttonStyle(.borderless)
                }
                .padding(.horizontal, BlocksmithSpacing.md)
                .padding(.vertical, BlocksmithSpacing.sm)
            }
        }
    }

    private var otherAccountsSection: some View {
        VStack(alignment: .leading, spacing: BlocksmithSpacing.xs) {
            Text(viewModel.activeAccount != nil ? "Other Accounts" : "Signed-In Accounts")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            groupedCard {
                VStack(spacing: 0) {
                    ForEach(Array(viewModel.otherAccounts.enumerated()), id: \.element.id) { index, account in
                        if index > 0 {
                            insetDivider
                        }
                        otherAccountRow(account)
                    }
                }
            }
        }
    }

    private func otherAccountRow(_ account: MinecraftAccount) -> some View {
        let isRefreshing = viewModel.refreshingAccountID == account.id

        return HStack(spacing: BlocksmithSpacing.sm) {
            AccountAvatarView(account: account, size: 36)

            VStack(alignment: .leading, spacing: 2) {
                Text(account.username)
                    .font(.headline)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Circle()
                        .fill(sessionColor(for: account))
                        .frame(width: 6, height: 6)
                    Text(sessionShortLabel(for: account))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 0)

            if isRefreshing {
                ProgressView()
                    .controlSize(.small)
            }

            Button("Set Active") {
                Task { _ = await viewModel.setActiveAccount(account) }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Menu {
                Button("Refresh Session") {
                    Task { _ = await viewModel.refreshAccount(account) }
                }
                .disabled(viewModel.refreshingAccountID != nil || !viewModel.isOAuthConfigured)

                Button("Re-authenticate") {
                    triggerSignIn()
                }
                .disabled(viewModel.isSigningIn || !viewModel.isOAuthConfigured)

                Button("Copy UUID") {
                    copyUUID(for: account)
                }

                Divider()

                Button("Sign Out", role: .destructive) {
                    viewModel.accountPendingSignOut = account
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.horizontal, BlocksmithSpacing.md)
        .padding(.vertical, BlocksmithSpacing.sm)
    }

    private var addAccountGroupedRow: some View {
        groupedCard {
            Button {
                triggerSignIn()
            } label: {
                HStack(spacing: BlocksmithSpacing.sm) {
                    if viewModel.isSigningIn {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 20, height: 20)
                    } else {
                        Image(systemName: "person.badge.plus")
                            .font(.body.weight(.medium))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 20, height: 20)
                    }

                    Text("Add Another Microsoft Account")
                        .font(.body.weight(.medium))
                        .foregroundStyle(Color.accentColor)

                    Spacer(minLength: 0)

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, BlocksmithSpacing.md)
                .padding(.vertical, BlocksmithSpacing.sm)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(isHoveringAddAccount ? Color.primary.opacity(0.04) : Color.clear)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(viewModel.isSigningIn || !viewModel.isOAuthConfigured)
            .onHover { isHoveringAddAccount = $0 }
        }
    }

    private func detailRow<Content: View>(
        label: String,
        @ViewBuilder value: () -> Content
    ) -> some View {
        HStack(alignment: .center, spacing: BlocksmithSpacing.md) {
            Text(label)
                .font(.callout)
                .foregroundStyle(.primary)
            Spacer(minLength: BlocksmithSpacing.sm)
            value()
        }
        .padding(.horizontal, BlocksmithSpacing.md)
        .padding(.vertical, 10)
    }

    private func groupedCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .background(
                Color(nsColor: .controlBackgroundColor).opacity(0.65),
                in: RoundedRectangle(cornerRadius: BlocksmithRadius.lg, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: BlocksmithRadius.lg, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: BlocksmithRadius.lg, style: .continuous))
    }

    private var insetDivider: some View {
        Divider()
            .padding(.horizontal, BlocksmithSpacing.md)
    }

    private func messageBanner(
        text: String,
        systemImage: String,
        tint: Color,
        onDismiss: @escaping () -> Void
    ) -> some View {
        tintedBanner(tint: tint) {
            Image(systemName: systemImage)
                .foregroundStyle(tint)

            Text(text)
                .font(.subheadline)

            Spacer(minLength: 0)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Dismiss")
        }
    }

    private func tintedBanner<Content: View>(
        tint: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .center, spacing: BlocksmithSpacing.sm) {
            content()
        }
        .padding(.horizontal, BlocksmithSpacing.md)
        .padding(.vertical, BlocksmithSpacing.sm)
        .background(
            tint.opacity(0.10),
            in: RoundedRectangle(cornerRadius: BlocksmithRadius.md, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: BlocksmithRadius.md, style: .continuous)
                .strokeBorder(tint.opacity(0.24), lineWidth: 1)
        )
    }

    private func sessionColor(for account: MinecraftAccount) -> Color {
        if account.isTokenExpired() {
            .orange
        } else if account.needsRefresh() {
            .yellow
        } else {
            .green
        }
    }

    private func sessionShortLabel(for account: MinecraftAccount) -> String {
        if account.isTokenExpired() {
            "Session expired"
        } else if account.needsRefresh() {
            "Expiring soon"
        } else {
            "Session valid"
        }
    }

    private func copyUUID(for account: MinecraftAccount) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(account.formattedMinecraftUUID, forType: .string)
        copiedAccountID = account.id
        Task {
            try? await Task.sleep(for: .seconds(2))
            if copiedAccountID == account.id {
                copiedAccountID = nil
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
