# ADR-009: Microsoft OAuth + PKCE with macOS Keychain Storage

- **Status:** Accepted
- **Date:** 2026-11-30

## Context

Legitimate Minecraft authentication requires chaining Microsoft Identity OAuth 2.0, Xbox Live, XSTS, and Minecraft Services tokens. Storing sensitive refresh or access tokens in plaintext JSON files or embedding client secrets in a native desktop binary creates severe security risks.

## Decision

Isolate all authentication behind the `MinecraftAuthenticating` protocol in `BlocksmithInfrastructure`:

- Use a system-browser native OAuth 2.0 flow (`ASWebAuthenticationSession`) with cryptographically random `state` and **PKCE (`S256`)** — **never** embed a confidential client secret in the app.
- Store refresh tokens and Minecraft access tokens strictly inside the **macOS Keychain** (`Security.framework`, service `com.blocksmith.launcher.auth`).
- Store only non-secret account profile metadata (`username`, `minecraftUUID`, expiry timestamps) in `config/accounts.json`.
- Enforce strict log redaction so tokens and auth headers never appear in `OSLog` or the Console view.

## Consequences

- **Positive:** Follows Apple and Microsoft native desktop security best practices; credentials are encrypted by macOS Keychain and isolated behind one replaceable provider.
- **Negative / Trade-offs:** Requires configuring a public-client Microsoft Entra/Azure App Registration with native macOS redirect URI before M7 live login testing.

## Alternatives Considered

1. **Storing tokens in `accounts.json`:** Rejected as insecure.
2. **Embedded WebView password scraping:** Rejected in favor of system-browser `ASWebAuthenticationSession` with PKCE.
