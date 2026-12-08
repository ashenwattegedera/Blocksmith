# Blocksmith Portable Mode — Feasibility & Implementation Plan

**Status:** Proposed — Post-M11 Future Plan  
**Date:** 2026-12-07  
**Scope:** Mac-to-Mac and external-drive portability for Blocksmith launcher data (`config/`, `instances/`, `assets/`, `libraries/`, `versions/`, `cache/`, `logs/`, `staging/`).

---

## 1. Executive Summary

Introducing a **Portable Mode**—where all Blocksmith application and game data live inside a self-contained directory that can be moved to an external drive or across Macs—is **highly feasible**.

Blocksmith's storage layer already funnels almost all reads and writes through a single injected `StoragePaths(rootURL:)` root and persists relative paths for instance directories, shared game artifacts, mods, and modpacks. Enabling full portable mode requires wiring startup root resolution, handling macOS-specific platform behaviors (Gatekeeper App Translocation, host Keychain boundaries, and external-drive filesystem quirks), and keeping host-specific caches/Java overrides from breaking across devices.

---

## 2. Current Architecture Readiness

### Strengths Already in Place
- **Single injected storage root:** `StoragePaths` (`BlocksmithCore/Sources/BlocksmithInfrastructure/Storage/StoragePaths.swift`) derives `config/`, `instances/`, `assets/`, `libraries/`, `versions/`, `cache/`, `logs/`, and `staging/` from one `rootURL`, injected once at `AppDependencies(storagePaths:)` (`BlocksmithApp/AppDependencies.swift`).
- **Relative persisted paths:**
  - `MinecraftInstance.relativeGameDirectory` (`BlocksmithDomain`) rejects leading `/` and `~`, keeping instance game folders relative to `StoragePaths.instancesDirectory`.
  - Shared `assets/`, `libraries/`, `versions/` (`StorageMaintenance`), installed content records (`FileInstanceContentRepository`), and modpack managed-file lists resolve relative paths dynamically against `StoragePaths.rootURL`.
- **Reserved custom root setting:** `LauncherSettings.customStorageRootPath` (`BlocksmithDomain`) is already persisted in `config/settings.json` and editable in Settings → Storage.
- **No App Sandbox restriction:** `ENABLE_APP_SANDBOX = NO` (`Blocksmith.xcodeproj/project.pbxproj`) eliminates the need for macOS security-scoped bookmarks when accessing sibling folders or external drives (macOS still prompts once per external volume under TCC Removable Volumes).

---

## 3. Gaps & macOS Platform Constraints

### 3.1 Startup Root Resolution (Primary Gap)
- `BlocksmithApp` (`BlocksmithApp/BlocksmithApp.swift`) currently constructs `AppDependencies()` using `.defaultApplicationSupport()` unconditionally, and `LauncherSettings.customStorageRootPath` is not yet consulted during boot to relocate `StoragePaths`.
- **Target resolution precedence (modeled after Prism Launcher / MultiMC):**
  1. Explicit launch override (`--data-dir <path>` CLI argument or `BLOCKSMITH_DATA_DIR` environment variable)
  2. Sibling portable marker or folder next to `Blocksmith.app` (e.g., `portable.txt` or `BlocksmithData/` beside `Bundle.main.bundleURL.deletingLastPathComponent()`)
  3. `customStorageRootPath` configured in default `settings.json` (supports keeping `Blocksmith.app` in `/Applications` while storing data on an external SSD)
  4. Default `~/Library/Application Support/Blocksmith/`

### 3.2 macOS Gatekeeper App Translocation
- If a quarantined `Blocksmith.app` + sibling data folder is copied from a removable drive or unzipped directly onto a new Mac, macOS Gatekeeper launches the app from a **read-only randomized translocation path** (`/private/var/folders/.../AppTranslocation/...`).
- In that state, `Bundle.main.bundleURL` no longer points to the USB/SSD directory, causing sibling-folder auto-discovery to miss the portable folder.
- **Mitigation:** Detect translocation at startup (check bundle path for `/AppTranslocation/` or read-only parent directory), surface a clear warning with remediation steps, and always support **External Data Folder Mode** via a folder picker / `customStorageRootPath` rather than relying solely on next-to-`.app` placement.

### 3.3 Authentication & Keychain Portability
- `FileAccountRepository` stores non-secret profile metadata (`config/accounts.json`) inside `StoragePaths`, whereas `KeychainTokenStore` persists Microsoft/Xbox/Minecraft OAuth tokens in the **host Mac's Keychain** (`com.blocksmith.launcher.auth`).
- Moving the data folder to another Mac carries account profiles cleanly, but `KeychainTokenStore.loadTokens(for:)` returns `nil` on the new machine.
- **Design options:**
  - **Recommended default (Best security):** Keep OAuth refresh/access tokens bound to each Mac's local Keychain (avoiding plaintext credentials on removable drives). Surface an explicit **"Sign in on this Mac"** badge/action when `accounts.json` references an account missing local Keychain tokens.
  - **Optional Phase 3 enhancement:** Add an opt-in passphrase-encrypted `TokenStoring` implementation (e.g., `EncryptedFileTokenStore` storing an AES-GCM + PBKDF2/Argon2 vault at `config/tokens.vault`), unlocked once per launcher session.

### 3.4 Machine-Specific Java Runtime Overrides
- `MinecraftInstance.javaPath` and `LauncherSettings.defaultJavaPath` persist absolute host paths (e.g., `/Library/Java/JavaVirtualMachines/...`), while `JavaRuntimeDetector` currently probes only host JDKs via `/usr/libexec/java_home -V`.
- Moving to a Mac without that exact JDK path (or without any Java installed) will break saved overrides.
- **Mitigations:**
  - When a saved override path does not exist on the active machine, fall back cleanly to `JavaRuntimeDetector` auto-detection with a non-blocking warning instead of failing immediately.
  - Optionally support `<root>/runtimes/` for self-contained portable Apple Silicon JDKs referenced by relative path.

### 3.5 Residual Host Caches & Window State
- `URLSessionHTTPClient` (`URLSession.shared`) and SwiftUI `AsyncImage` (`URLCache.shared`) write HTTP/image caches under `~/Library/Caches/com.blocksmith.launcher` and `~/Library/HTTPStorages/com.blocksmith.launcher`; macOS AppKit/SwiftUI also writes window/plist preferences to `~/Library/Preferences/com.blocksmith.launcher.plist`.
- **Mitigation:** In portable mode, construct a dedicated `URLSessionConfiguration` with a `URLCache` stored at `paths.cacheDirectory` (or ephemeral storage) so downloaded icons and API responses stay inside the portable root.

### 3.6 External Drive Filesystems (`APFS` vs `ExFAT`) & Concurrency
- **APFS-formatted external SSDs:** Support atomic writes, Unix permissions, symlinks, and fast small-file I/O cleanly.
- **ExFAT / FAT32 USB drives:**
  - Lack POSIX symlinks and reliable execute bits (`chmod +x` or `noexec` mounts can prevent extracted native `.dylib` binaries or bundled JDKs from running).
  - macOS creates AppleDouble metadata files (`._*.jar`, `._*`) on ExFAT volumes. Although `FileInstanceContentRepository` filters hidden files with `.skipsHiddenFiles`, **Minecraft mod loaders (Fabric/Forge/NeoForge) can still crash if `._*.jar` files sit in `mods/`**. Blocksmith should detect and clean AppleDouble files on non-APFS volumes before launch.
  - `AtomicJSONFileStore` uses temp files plus `replaceItemAt`, which should be integration-tested against mounted ExFAT disk images (`hdiutil` in CI/local verification) with a safe fallback if needed.
- **Shared/cloud-synced drives (iCloud Drive, NAS):** Create an advisory `blocksmith.lock` file at the active root so two machines do not mutate the same `instances/` or `assets/` simultaneously.
- **OS boundary:** Because Blocksmith is a native macOS app (`Swift`/`SwiftUI` + macOS `arm64` natives/JDKs), Portable Mode targets **Mac-to-Mac** portability; raw `saves/`, `config/`, and `mods/` folders remain standard Minecraft layouts if inspected elsewhere.

---

## 4. Phased Implementation Plan

### Phase 1 — Portable & Relocatable Data Root
1. Add `StorageRootResolver` in `BlocksmithInfrastructure` implementing the 4-step precedence (`--data-dir` / `BLOCKSMITH_DATA_DIR` → sibling marker/folder → `customStorageRootPath` → Application Support) plus App Translocation detection.
2. Wire `StorageRootResolver` into `BlocksmithApp` startup and pass the resolved `StoragePaths` and mode metadata (`StorageRootResolution`: source, translocation warning, read/write check) into `AppDependencies`.
3. Update Settings → Storage (`SettingsView` + `SettingsViewModel`) with:
   - Live status badge (`Default`, `Custom Root`, `Portable Mode`) and active path readout.
   - Native folder picker ("Choose Data Folder…") + "Switch & Restart" prompt (plus optional copy/migrate helper).
4. Add graceful fallback in Java resolution when `defaultJavaPath` or `instance.javaPath` is missing on the current Mac.
5. Update `AccountsView` / `AccountCoordinator` to clearly flag accounts present in `accounts.json` whose tokens do not exist in the local Mac's Keychain (`"Sign in on this Mac"`).
6. Configure `URLSessionHTTPClient` with a `paths.cacheDirectory`-backed `URLCache` when running in portable/custom-root mode.

### Phase 2 — External Drive Hardening & Volume Hygiene
1. Add an advisory root lockfile (`blocksmith.lock` storing host + PID + timestamp) to warn when opening a folder already in use on another Mac.
2. Detect filesystem volume type (APFS vs ExFAT/MSDOS) via `URLResourceKey.volumeFormatNameKey` / `volumeLocalizedFormatDescriptionKey` and warn users before installing onto `ExFAT` if execute permissions or symlink restrictions apply.
3. Clean or strip AppleDouble `._*` metadata files inside `mods/`, `resourcepacks/`, `shaderpacks/`, and `natives/` prior to Minecraft launch.
4. Add automated ExFAT disk-image storage/atomic-write tests in `BlocksmithInfrastructureTests`.

### Phase 3 — Self-Contained Runtimes & Optional Encrypted Token Vault *(Optional)*
1. Support `<root>/runtimes/` relative Java executables and optionally manage portable macOS `arm64` JDK bundles inside the portable folder so target Macs require zero system JDK setup.
2. Add an opt-in passphrase-protected `EncryptedFileTokenStore` (`config/tokens.vault`, conforming to `TokenStoring`) for zero-relogin portability across Macs while preserving local Keychain as the default.

---

## 5. Verification Checklist (When Implemented)
- Launching with `BLOCKSMITH_DATA_DIR` or `--data-dir` isolates 100% of config, instances, assets, libraries, versions, logs, and HTTP caches to that folder while leaving `~/Library/Application Support/Blocksmith/` untouched.
- Moving the folder to a second path (simulating a second Mac / empty Keychain) loads all instances cleanly, falls back gracefully if a saved `javaPath` is missing, and prompts clearly to re-authenticate accounts missing Keychain tokens without crashing.
- Running from an APFS disk image and an ExFAT disk image verifies `AtomicJSONFileStore`, download staging, and AppleDouble (`._*`) cleanup.
