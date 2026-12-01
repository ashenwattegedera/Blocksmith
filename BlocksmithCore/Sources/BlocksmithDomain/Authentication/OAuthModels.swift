import Foundation

/// Configuration for Microsoft OAuth 2.0 + Xbox Live + Minecraft Services endpoints.
public struct OAuthConfiguration: Sendable, Equatable {
    public static let defaultRedirectURI = URL(string: "blocksmith://auth/callback")!
    public static let defaultScopes = ["XboxLive.signin", "offline_access"]
    public static let defaultAuthorizeEndpoint = URL(string: "https://login.microsoftonline.com/consumers/oauth2/v2.0/authorize")!
    public static let defaultTokenEndpoint = URL(string: "https://login.microsoftonline.com/consumers/oauth2/v2.0/token")!
    public static let defaultXboxLiveAuthenticateEndpoint = URL(string: "https://user.auth.xboxlive.com/user/authenticate")!
    public static let defaultXSTSAuthorizeEndpoint = URL(string: "https://xsts.auth.xboxlive.com/xsts/authorize")!
    public static let defaultMinecraftLoginEndpoint = URL(string: "https://api.minecraftservices.com/authentication/login_with_xbox")!
    public static let defaultMinecraftEntitlementsEndpoint = URL(string: "https://api.minecraftservices.com/entitlements/mcstore")!
    public static let defaultMinecraftProfileEndpoint = URL(string: "https://api.minecraftservices.com/minecraft/profile")!

    public let clientID: String
    public let redirectURI: URL
    public let scopes: [String]
    public let authorizeEndpoint: URL
    public let tokenEndpoint: URL
    public let xboxLiveAuthenticateEndpoint: URL
    public let xstsAuthorizeEndpoint: URL
    public let minecraftLoginEndpoint: URL
    public let minecraftEntitlementsEndpoint: URL
    public let minecraftProfileEndpoint: URL

    public init(
        clientID: String,
        redirectURI: URL = OAuthConfiguration.defaultRedirectURI,
        scopes: [String] = OAuthConfiguration.defaultScopes,
        authorizeEndpoint: URL = OAuthConfiguration.defaultAuthorizeEndpoint,
        tokenEndpoint: URL = OAuthConfiguration.defaultTokenEndpoint,
        xboxLiveAuthenticateEndpoint: URL = OAuthConfiguration.defaultXboxLiveAuthenticateEndpoint,
        xstsAuthorizeEndpoint: URL = OAuthConfiguration.defaultXSTSAuthorizeEndpoint,
        minecraftLoginEndpoint: URL = OAuthConfiguration.defaultMinecraftLoginEndpoint,
        minecraftEntitlementsEndpoint: URL = OAuthConfiguration.defaultMinecraftEntitlementsEndpoint,
        minecraftProfileEndpoint: URL = OAuthConfiguration.defaultMinecraftProfileEndpoint
    ) {
        self.clientID = clientID
        self.redirectURI = redirectURI
        self.scopes = scopes
        self.authorizeEndpoint = authorizeEndpoint
        self.tokenEndpoint = tokenEndpoint
        self.xboxLiveAuthenticateEndpoint = xboxLiveAuthenticateEndpoint
        self.xstsAuthorizeEndpoint = xstsAuthorizeEndpoint
        self.minecraftLoginEndpoint = minecraftLoginEndpoint
        self.minecraftEntitlementsEndpoint = minecraftEntitlementsEndpoint
        self.minecraftProfileEndpoint = minecraftProfileEndpoint
    }

    /// URL scheme registered with `ASWebAuthenticationSession` to intercept the OAuth redirect.
    public var callbackURLScheme: String {
        redirectURI.scheme ?? "blocksmith"
    }

    /// Returns `true` when a non-empty OAuth application client ID has been supplied.
    public var isConfigured: Bool {
        !clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Resolves OAuth configuration from process environment variables first, falling back to `Info.plist`.
    public static func fromEnvironment(
        _ environment: [String: String] = ProcessInfo.processInfo.environment,
        bundleInfo: [String: Any]? = Bundle.main.infoDictionary
    ) -> OAuthConfiguration {
        let envClientID = environment["BLOCKSMITH_MICROSOFT_CLIENT_ID"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let plistClientID = (bundleInfo?["BlocksmithMicrosoftClientID"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let resolvedClientID: String
        if let envClientID, !envClientID.isEmpty {
            resolvedClientID = envClientID
        } else if let plistClientID, !plistClientID.isEmpty {
            resolvedClientID = plistClientID
        } else {
            resolvedClientID = ""
        }

        let envRedirect = environment["BLOCKSMITH_MICROSOFT_REDIRECT_URI"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let plistRedirect = (bundleInfo?["BlocksmithMicrosoftRedirectURI"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let redirectURL: URL
        if let envRedirect, !envRedirect.isEmpty, let parsed = URL(string: envRedirect) {
            redirectURL = parsed
        } else if let plistRedirect, !plistRedirect.isEmpty, let parsed = URL(string: plistRedirect) {
            redirectURL = parsed
        } else {
            redirectURL = OAuthConfiguration.defaultRedirectURI
        }

        return OAuthConfiguration(clientID: resolvedClientID, redirectURI: redirectURL)
    }
}

/// Generated Microsoft OAuth 2.0 + PKCE authorization session state and URL.
public struct OAuthAuthorizationRequest: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible {
    public let authorizationURL: URL
    public let callbackURLScheme: String
    public let state: String
    public let codeVerifier: String
    public let codeChallenge: String

    public init(
        authorizationURL: URL,
        callbackURLScheme: String,
        state: String,
        codeVerifier: String,
        codeChallenge: String
    ) {
        self.authorizationURL = authorizationURL
        self.callbackURLScheme = callbackURLScheme
        self.state = state
        self.codeVerifier = codeVerifier
        self.codeChallenge = codeChallenge
    }

    public var description: String {
        "OAuthAuthorizationRequest(callbackURLScheme: \(callbackURLScheme), <redacted>)"
    }

    public var debugDescription: String {
        "OAuthAuthorizationRequest(callbackURLScheme: \(callbackURLScheme), <redacted>)"
    }

    /// Validates an OAuth redirect callback URL against `expectedState` and extracts the authorization code.
    public static func validateCallbackURL(_ callbackURL: URL, expectedState: String) throws -> String {
        guard let components = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false) else {
            throw AccountError.missingAuthorizationCode
        }

        let queryItems = components.queryItems ?? []
        func value(named name: String) -> String? {
            queryItems.first(where: { $0.name == name })?.value
        }

        if let errorCode = value(named: "error"), !errorCode.isEmpty {
            if errorCode == "access_denied" {
                throw AccountError.userCancelled
            }
            throw AccountError.oauthError(code: errorCode, description: value(named: "error_description"))
        }

        guard let returnedState = value(named: "state"), !returnedState.isEmpty, returnedState == expectedState else {
            throw AccountError.stateMismatch
        }

        guard let code = value(named: "code"), !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AccountError.missingAuthorizationCode
        }

        return code
    }
}

/// Combined non-secret profile metadata and Keychain token bundle produced after authentication.
public struct AuthenticatedSession: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible {
    public let account: MinecraftAccount
    public let tokens: AccountTokenBundle

    public init(account: MinecraftAccount, tokens: AccountTokenBundle) {
        self.account = account
        self.tokens = tokens
    }

    public var description: String {
        "AuthenticatedSession(accountID: \(account.id.uuidString), username: \(account.username), tokens: <redacted>)"
    }

    public var debugDescription: String {
        "AuthenticatedSession(accountID: \(account.id.uuidString), username: \(account.username), tokens: <redacted>)"
    }
}
