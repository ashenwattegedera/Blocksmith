# Blocksmith Implementation Roadmap

**Version:** 1.0  
**Date:** 2026-11-30

---

## 1. Release Strategy

Blocksmith is built incrementally across **11 milestones**, delivering a runnable, tested macOS application at every milestone rather than developing an invisible backend for months.

### Target 1: First Working Release (MVP = M1–M6)

M1 through M6 constitute the first functional release of Blocksmith. Acceptance criteria for MVP completion:

- [x] Application launches as a native macOS 14+ (`arm64`) SwiftUI app (`Blocksmith.app`).
- [x] User can create, edit, clone, and delete multiple independent Minecraft instances.
- [x] User can browse and select a Minecraft version from Mojang's official manifest.
- [x] Launcher resolves version metadata and downloads all required client JARs, libraries, natives, and assets into the shared cache with SHA-1 verification.
- [x] Launcher detects installed system Java runtimes (`/usr/libexec/java_home -V`) and matches the required Java major version for the selected Minecraft version.
- [x] Launcher constructs accurate JVM and game arguments (evaluating Mojang OS/arch rules and substituting variables).
- [x] Launcher starts Minecraft via `Foundation.Process`, monitors lifecycle/exit status, and streams live logs to the native Console view.
- [x] Instances remain isolated (`saves/`, `mods/`, `config/`, `resourcepacks/`, `shaderpacks/`) while sharing `assets/`, `libraries/`, and `versions/`.

> **Testing rule for MVP (pre-M7):** For end-to-end launch verification before M7 Microsoft authentication is complete, use a legitimate authenticated session or offline/demo launch profile strictly within local integration verification — never bypass or pirate Mojang authentication.

### Target 2: Full Ecosystem (M7–M11)

Adds Microsoft/Xbox/Minecraft authentication, Fabric/Forge/NeoForge/Quilt mod loaders, Modrinth/CurseForge mod management, modpack import/export, and signed/notarized macOS release engineering.

---

## 2. Milestone Breakdown (M1–M11)

### M1 — Foundation (Sprint 1)
- **Goal:** Establish a compiling, CI-verified Swift 6 native macOS app shell paired with the `BlocksmithCore` modular monolith and persistent JSON instance storage.
- **Dependencies:** None (starting milestone).
- **In-Scope Deliverables:**
  - Xcode macOS app project (`Blocksmith`) + local `BlocksmithCore` Swift package (`BlocksmithDomain`, `BlocksmithApplication`, `BlocksmithInfrastructure`).
  - `AppDependencies` composition root and `OSLog` logger wrapper.
  - `MinecraftInstance` and `LoaderConfiguration` models + schema-versioned atomic JSON `InstanceRepository`.
  - `NavigationSplitView` shell with initial `LibraryView`, `LibraryViewModel`, and `SettingsView` skeleton.
  - Initial unit tests (`BlocksmithDomainTests`, `BlocksmithApplicationTests`, `BlocksmithInfrastructureTests`), `.gitignore`, and `.github/workflows/ci.yml`.
- **Explicit Non-Goals:** No Mojang network calls, no download engine, no Java detection/process launching, no Microsoft OAuth, no mod loaders/modpacks.
- **Modules Touched:** `App`, `Features/Library`, `Features/Settings`, `Application`, `Instances`, `Storage`.
- **Verification:** `swift build`, `swift test`, and `xcodebuild` pass on Apple Silicon; app opens natively and persists sample/created instances across restarts.

### M2 — Native Interface
- **Goal:** Complete the primary macOS UI screens, design system, and settings flows backed by repository protocols (using mock/local state where backend engines arrive in M3–M5).
- **Dependencies:** M1.
- **In-Scope Deliverables:**
  - `DesignSystem` tokens and reusable components.
  - `LibraryView` grid/list switch, search/filter (`All`, `Vanilla`, `Modded`, `Modpacks`), `InstanceContextMenu`, empty states, and keyboard shortcuts.
  - `InstanceEditorView` (General, Java, Memory, Arguments, Directory).
  - `DownloadsView` and `ConsoleView` UI shells bound to ViewModels.
  - Native `Settings` scene tabs (General, Minecraft, Java, Downloads, Storage).
- **Explicit Non-Goals:** Real network downloads or real Minecraft launching.
- **Modules Touched:** `DesignSystem`, `Features/Library`, `Features/InstanceEditor`, `Features/Downloads`, `Features/Console`, `Features/Settings`.
- **Verification:** SwiftUI previews/UI tests verify navigation, sheet presentation, and state updates without business logic in views.

### M3 — Minecraft Metadata
- **Goal:** Implement Mojang version manifest retrieval, caching, version JSON parsing, `inheritsFrom` merging, and macOS ARM64 library/rule evaluation.
- **Dependencies:** M1.
- **In-Scope Deliverables:**
  - `MojangAPIClient` (`URLSession`) + `HTTPClient` protocol for deterministic mocking.
  - Models for `version_manifest_v2.json`, version details, libraries, natives, asset index, and `javaVersion`.
  - Version inheritance resolver and OS/arch rule evaluator (`osx`, `arm64`).
  - Recorded JSON fixtures in `Fixtures/` and comprehensive parser/rule unit tests.
- **Explicit Non-Goals:** Downloading full asset/library binaries or launching Java.
- **Modules Touched:** `Minecraft`, `Storage`.
- **Verification:** Unit and fixture integration tests resolve vanilla profiles accurately offline.

### M4 — Installation Engine
- **Goal:** Build the concurrent, verified, cancellable download engine and 7-stage installation pipeline with atomic staging and crash recovery.
- **Dependencies:** M3.
- **In-Scope Deliverables:**
  - `DownloadEngine` actor implementing `Downloading` (bounded concurrency, retry with exponential backoff, SHA-1 verification via `CryptoKit`, `.part` atomic moves, cache short-circuit).
  - `InstallationCoordinator` driving the 7-stage pipeline (`staging/<op-id>/`, startup cleanup).
  - Live progress streaming wired to `DownloadsView`.
- **Explicit Non-Goals:** Mod loader installers (M8) or modpack archives (M10).
- **Modules Touched:** `Downloads`, `Application`, `Minecraft`, `Storage`, `Features/Downloads`.
- **Verification:** Simulated download server/mock HTTP tests verify retry, SHA-1 rejection, cancellation, concurrent install deduplication, and interrupted-install recovery.

### M5 — Java & Launching
- **Goal:** Detect system Java runtimes, construct Mojang launch arguments, start `Foundation.Process`, and stream live logs to the Console.
- **Dependencies:** M2, M4.
- **In-Scope Deliverables:**
  - `JavaRuntimeDetector` parsing `/usr/libexec/java_home -V` and `java -version` + architecture detection.
  - `JavaRuntimeResolver` enforcing Mojang `javaVersion.majorVersion` compatibility (Java 8 / 17 / 21+).
  - `LaunchArgumentBuilder` handling JVM/game rules and `${placeholder}` substitution.
  - `JavaProcessManager` + `ProcessRegistry` actor launching via argument arrays, streaming `stdout`/`stderr`, writing rotating logs, and detecting `crash-reports/`.
- **Explicit Non-Goals:** Microsoft online token injection (M7).
- **Modules Touched:** `Runtime`, `Launch`, `Application`, `Features/Console`, `Features/InstanceEditor`.
- **Verification:** Unit tests validate argument arrays and Java version matching; process tests capture stdout/stderr/exit status from a mock subprocess; E2E test launches a vanilla installation.

### M6 — Instance Management
- **Goal:** Complete full instance lifecycle operations: create wizard, clone, edit, delete (guarded while running), and basic local import/export.
- **Dependencies:** M4, M5.
- **In-Scope Deliverables:**
  - New Instance sheet (name, version picker, icon, memory defaults).
  - Clone instance (copying `instance.json` with new UUID and `minecraft/` saves/mods/config without duplicating shared cache).
  - Delete instance guarded by `ProcessRegistry.isRunning(id)`.
  - Open in Finder / Export & Import instance archive.
- **Explicit Non-Goals:** CurseForge/Modrinth modpack format imports (M10).
- **Modules Touched:** `Instances`, `Application`, `Features/Library`, `Features/InstanceEditor`.
- **Verification:** Filesystem tests verify clone isolation, running-instance delete rejection, and clean cleanup.

### M7 — Authentication
- **Goal:** Support legitimate Microsoft account sign-in, Xbox/XSTS/Minecraft token exchange, multi-account switching, and Keychain credential security.
- **Dependencies:** M5.
- **In-Scope Deliverables:**
  - `ASWebAuthenticationSession` OAuth 2.0 + PKCE flow.
  - Xbox Live -> XSTS -> Minecraft Services -> Entitlement & Profile chain.
  - macOS Keychain storage (`com.blocksmith.launcher.auth`), `accounts.json` profile metadata, automatic token refresh.
  - `AccountsView` (sign in, switch active account, sign out, re-authenticate).
  - Wire authenticated player name, UUID, and access token into `LaunchArgumentBuilder`.
- **Explicit Non-Goals:** Mod loader or mod management features.
- **Modules Touched:** `Authentication`, `Application`, `Launch`, `Features/Accounts`.
- **Verification:** Token chain unit tests with mocked responses, Keychain CRUD tests, zero-token-in-logs/JSON audit, live authenticated Minecraft launch.

### M8 — Mod Loaders
- **Goal:** Plug Fabric, Forge, NeoForge, and Quilt into the installation and launch engines via `ModLoaderInstalling`.
- **Dependencies:** M4, M5.
- **In-Scope Deliverables:**
  - `ModLoaderRegistry` and `VanillaInstaller`.
  - `FabricInstaller` (Fabric Meta v2 API — **priority first**).
  - `QuiltInstaller` (Quilt Meta).
  - `ForgeInstaller` & `NeoForgeInstaller` (separate adapters handling installer/processor metadata).
  - Loader selection & version picker inside New Instance and `InstanceEditorView`.
- **Explicit Non-Goals:** Mod browsing/downloading UI (M9).
- **Modules Touched:** `Loaders`, `Minecraft`, `Application`, `Features/InstanceEditor`.
- **Verification:** Fixture tests for Fabric/Forge/NeoForge/Quilt profile inheritance + live launch of a Fabric instance.

### M9 — Mod Management
- **Goal:** Search, install, toggle, update, and remove mods, resource packs, and shader packs per instance.
- **Dependencies:** M6, M8.
- **In-Scope Deliverables:**
  - Modrinth API client (first) and CurseForge API client (second).
  - Compatibility filtering by instance Minecraft version and mod loader.
  - Dependency resolution and SHA-1/SHA-512 verification prior to placing `.jar`/`.zip` files.
  - Enable/disable (`.jar` / `.jar.disabled`) and pack management inside `InstanceEditorView` and `ModsView`.
- **Explicit Non-Goals:** Full modpack project import/export (M10).
- **Modules Touched:** `Mods`, `Downloads`, `Application`, `Features/Mods`, `Features/InstanceEditor`.
- **Verification:** Mocked API integration tests + mod dependency resolution tests.

### M10 — Modpack Ecosystem
- **Goal:** Import, export, and update modpacks from Modrinth (`.mrpack`), CurseForge, local ZIPs, and Prism/MultiMC archives, including drag-and-drop into the Library.
- **Dependencies:** M8, M9.
- **In-Scope Deliverables:**
  - `ModpackProvider` implementations (`Modrinth`, `CurseForge`, `LocalArchive`, `PrismMultiMC`).
  - Safe ZIP extraction (Zip-slip path traversal prevention + hash checks on referenced downloads).
  - Overrides application (`overrides/`, `client-overrides/`).
  - Drag-and-drop import into `LibraryView` and modpack update diffing.
- **Explicit Non-Goals:** Release distribution automation (M11).
- **Modules Touched:** `Modpacks`, `Instances`, `Loaders`, `Downloads`, `Features/Library`.
- **Verification:** Fixture `.mrpack` & Prism archive import tests + Zip-slip security test.

### M11 — Release Engineering *(Completed for `v1.0.0`)*
- **Goal:** Ship signed, notarized universal/ARM64 macOS releases with automated CI/CD packaging and user documentation.
- **Dependencies:** M1–M10.
- **In-Scope Deliverables:**
  - `BlocksmithApp/Info.plist` (embedding `BlocksmithMicrosoftClientID` & `blocksmith://auth/callback`) and `BlocksmithApp/Blocksmith.entitlements` (Hardened Runtime with App Sandbox disabled for system Java execution).
  - Reproducible packaging, signing, and optional `notarytool` notarization & stapling script ([`scripts/package_release.sh`](../scripts/package_release.sh)) generating `.app`, `.dmg`, `.zip`, and `SHA256SUMS.txt`.
  - GitHub Actions release workflow ([`.github/workflows/release.yml`](../.github/workflows/release.yml)).
  - Release engineering guide ([RELEASE_ENGINEERING.md](./RELEASE_ENGINEERING.md)), troubleshooting guide ([TROUBLESHOOTING.md](./TROUBLESHOOTING.md)), and [CHANGELOG.md](../CHANGELOG.md).
- **Verification:** `plutil -lint`, `codesign --verify --deep --strict`, `shasum -a 256 -c`, and `spctl -a -vv` (with Developer ID credentials).

### Post-M11 Future Enhancements

- **Portable & External-Drive Mode:** See [PORTABLE_MODE.md](./PORTABLE_MODE.md) for the feasibility assessment and 3-phase implementation plan covering startup `StoragePaths` resolution (`--data-dir`, sibling portable folder, and `customStorageRootPath`), App Translocation handling, host Keychain / Java fallback behavior, and external-drive (`APFS` / `ExFAT`) hardening.

---

## 3. Sprint 1 (M1 — Foundation) Task Breakdown

| # | Task | Deliverable |
| --- | --- | --- |
| 1 | Create Xcode project | macOS 14+ `Blocksmith` app target configured for Apple Silicon first |
| 2 | Create `BlocksmithCore` package | Local Swift Package with `swift-tools-version: 6.0` |
| 3 | Configure Swift 6 | Strict concurrency enabled across package and app targets |
| 4 | Create module boundaries | `BlocksmithDomain`, `BlocksmithApplication`, `BlocksmithInfrastructure` targets + folder layout |
| 5 | Configure dependency injection | `AppDependencies` composition root + `AppState` |
| 6 | Implement logging | `OSLog` logger wrapper (`com.blocksmith.launcher`) |
| 7 | Create navigation shell | `NavigationSplitView` sidebar + `WindowGroup` & `Settings` scenes |
| 8 | Implement initial Library screen | `LibraryView` + `@MainActor @Observable LibraryViewModel` |
| 9 | Create sample instance model | `MinecraftInstance` + `LoaderConfiguration` (`schemaVersion: 1`) |
| 10 | Add unit test targets | `BlocksmithDomainTests`, `BlocksmithApplicationTests`, `BlocksmithInfrastructureTests` |
| 11 | Configure GitHub Actions | `.github/workflows/ci.yml` on Apple Silicon macOS runner |

---

## 4. Technical Risk Register

| Risk | Likelihood | Impact | Mitigation |
| --- | --- | --- | --- |
| **Older Minecraft versions (< 1.19) lack native `osx-arm64` LWJGL libraries** | High | Medium | Detect missing `osx-arm64` natives cleanly; support selecting an `x86_64` Java runtime (via Rosetta 2) per instance and surface clear guidance in Instance Editor. |
| **Microsoft Azure / Minecraft Services OAuth app approval** | Medium | High | Design `MinecraftAuthenticating` cleanly behind a protocol in M1/M7; document Azure App Registration requirements early and test with developer accounts before release. |
| **Swift 6 strict concurrency sendability errors across `Foundation.Process` / `URLSession` delegates** | Medium | Medium | Isolate `Process` pipes and `URLSession` delegate callbacks inside dedicated actors or `@Sendable` continuations inside `BlocksmithInfrastructure`. |
| **Xcode `.xcodeproj` drift vs. `BlocksmithCore` SwiftPM changes** | Medium | Low | Keep 90% of code inside `BlocksmithCore/Package.swift` so SwiftPM tracks files automatically; minimize manual file additions inside `BlocksmithApp`. |
| **CurseForge API key & mod redistribution restrictions** | Medium | Medium | Prioritize Modrinth first (open API, no redistribution block); treat CurseForge API key as build-time secret/env config and honor external download flags. |

---

## 5. Git Workflow & Commit Conventions

### Branching Strategy

```text
main                    # Always releasable / milestone-tagged
└── develop             # Active integration branch
    ├── feature/app-foundation
    ├── feature/swiftui-library
    ├── feature/minecraft-metadata
    ├── feature/download-engine
    ├── feature/java-runtime
    ├── feature/launch-engine
    ├── feature/microsoft-auth
    └── feature/fabric-loader
```

### Conventional Commits

Format: `<type>(<scope>): <imperative summary>`

- **Types:** `feat`, `fix`, `refactor`, `test`, `docs`, `ci`, `chore`, `perf`
- **Scopes:** `app`, `library`, `editor`, `downloads`, `console`, `settings`, `minecraft`, `instances`, `runtime`, `launch`, `auth`, `loaders`, `mods`, `modpacks`, `storage`, `architecture`
- **Examples:**
  - `feat(library): add instance grid`
  - `feat(minecraft): implement version manifest client`
  - `feat(downloads): add concurrent download manager`
  - `feat(runtime): detect installed Java versions`
  - `fix(launch): resolve native library paths`
  - `test(instances): add instance cloning tests`
  - `docs(architecture): document module boundaries`

### Milestone Gate Checklist

Before merging a milestone branch into `main`:
1. All `swift test` and `xcodebuild test` checks pass without skipped assertions.
2. Zero Swift 6 concurrency warnings.
3. No architecture rule violations (verified by target imports and code review).
4. Relevant docs (`DATA_FORMAT.md`, `ROADMAP.md`) updated if any schema or contract changed.
