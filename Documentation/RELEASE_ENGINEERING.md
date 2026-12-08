# Blocksmith Release Engineering

**Version:** 1.0.0  
**Scope:** OAuth/CurseForge build configuration, Hardened Runtime signing, Apple notarization, `.dmg`/`.zip` packaging, and GitHub Actions release automation.

---

## 1. Bundle & Entitlement Configuration

- **`BlocksmithApp/Info.plist`** (merged with Xcode generated Info.plist keys via `GENERATE_INFOPLIST_FILE = YES`):
  - `BlocksmithMicrosoftClientID`: expands `$(BLOCKSMITH_MICROSOFT_CLIENT_ID)` (preconfigured to the Mojang-approved Blocksmith public OAuth Client ID `98b3610c-37f7-4760-810d-4438e299e53f`).
  - `BlocksmithMicrosoftRedirectURI`: `blocksmith://auth/callback`.
  - `BlocksmithCurseForgeAPIKey`: expands `$(BLOCKSMITH_CURSEFORGE_API_KEY)` (empty by default; override at build time or via `BLOCKSMITH_CURSEFORGE_API_KEY` env var).
  - `CFBundleURLTypes`: registers the `blocksmith://` URL scheme (`com.blocksmith.launcher.auth`).
- **`BlocksmithApp/Blocksmith.entitlements`**:
  - `com.apple.security.app-sandbox`: `false` — required so `JavaProcessManager` and `JavaRuntimeDetector` can inspect and execute system JDKs outside a sandbox container.
  - `com.apple.security.network.client`: `true` — permits outbound HTTPS connections under Hardened Runtime (`ENABLE_HARDENED_RUNTIME = YES`).

---

## 2. Local Release Packaging (`scripts/package_release.sh`)

Build, sign, package, and verify Release artifacts locally into `build/release/`:

```bash
# Apple Silicon (arm64) release build + full test verification
./scripts/package_release.sh --version 1.0.0 --build-number 1

# Universal (arm64 + x86_64) build, skipping pre-build tests
./scripts/package_release.sh --version 1.0.0 --build-number 1 --universal --skip-tests
```

Outputs placed in `build/release/`:
- `Blocksmith.app`
- `Blocksmith-<version>-macos-<arch>.dmg` (compressed `UDZO` image containing `Blocksmith.app` and `/Applications` symlink)
- `Blocksmith-<version>-macos-<arch>.zip`
- `SHA256SUMS.txt`

### Signed & Notarized Local Builds
Export your Developer ID identity and `notarytool` credentials before invoking `./scripts/package_release.sh`:

```bash
export DEVELOPER_ID_APPLICATION="Developer ID Application: Your Name (TEAMID)"
export NOTARYTOOL_PROFILE="blocksmith-notary"
# Or: APPLE_ID, APPLE_TEAM_ID, APPLE_APP_SPECIFIC_PASSWORD
./scripts/package_release.sh --version 1.0.0
```

Without `DEVELOPER_ID_APPLICATION`, the script applies an ad-hoc signature (`-`) with Hardened Runtime entitlements, which runs locally but displays macOS Gatekeeper warnings on other Macs (see [TROUBLESHOOTING.md](./TROUBLESHOOTING.md)).

---

## 3. GitHub Actions Release Workflow (`.github/workflows/release.yml`)

The Release workflow triggers automatically on `v*.*.*` tag pushes (`git tag v1.0.0 && git push origin v1.0.0`) or manually via **Actions › Release › Run workflow**.

| Secret | Required? | Purpose |
| --- | --- | --- |
| `MACOS_CERT_P12_BASE64` | Optional (for distribution signing) | Base64-encoded `.p12` Developer ID Application certificate |
| `MACOS_CERT_PASSWORD` | Optional | Password protecting the `.p12` certificate |
| `DEVELOPER_ID_APPLICATION` | Optional | Signing identity string (e.g. `Developer ID Application: ...`) |
| `APPLE_ID` | Optional (for notarization) | Apple Developer account email |
| `APPLE_TEAM_ID` | Optional | 10-character Apple Developer Team ID |
| `APPLE_APP_SPECIFIC_PASSWORD` | Optional | App-specific password for `xcrun notarytool submit` |
| `BLOCKSMITH_CURSEFORGE_API_KEY` | Optional | CurseForge Core v1 API key embedded at build time |
| `BLOCKSMITH_MICROSOFT_CLIENT_ID` | Optional | Overrides the default Xcode build setting Client ID if needed |

---

## 4. Verification Commands

```bash
# Inspect embedded Info.plist values
/usr/libexec/PlistBuddy -c "Print :BlocksmithMicrosoftClientID" build/release/Blocksmith.app/Contents/Info.plist
/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" build/release/Blocksmith.app/Contents/Info.plist

# Verify code signature & entitlements
codesign --verify --deep --strict --verbose=2 build/release/Blocksmith.app
codesign -d --entitlements - build/release/Blocksmith.app

# Verify Gatekeeper acceptance (for Developer ID + notarized builds)
spctl -a -vv -t exec build/release/Blocksmith.app

# Verify archive checksums
(cd build/release && shasum -a 256 -c SHA256SUMS.txt)
```
