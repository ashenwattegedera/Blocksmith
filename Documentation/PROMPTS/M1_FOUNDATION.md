# AI-Agent Implementation Prompt: Milestone 1 — Foundation (Sprint 1)

Use this prompt to implement **M1 — Foundation** in a clean, strictly scoped pass. Do **not** implement features from M2–M11 prematurely.

---

## Prompt

You are implementing **Milestone 1 (`M1 — Foundation`)** of **Blocksmith**, a native macOS Minecraft launcher written in **Swift 6** and **SwiftUI** for **macOS 14.0+ (Sonoma)**, Apple Silicon (`arm64`) first.

Before writing any code, read and follow these repository documents as your source of truth:
1. [Architecture Specification](../ARCHITECTURE.md)
2. [Data Format & Storage Specification](../DATA_FORMAT.md)
3. [Coding Conventions](../CODING_CONVENTIONS.md)
4. [Testing Strategy](../TESTING_STRATEGY.md)
5. [ADR-001 through ADR-010](../DECISIONS/README.md)

### Goal of M1
Produce a cleanly compiling, CI-tested native macOS application (`Blocksmith.xcodeproj` / `BlocksmithApp`) backed by the `BlocksmithCore` local Swift 6 package, dependency injection, `OSLog` logging, `NavigationSplitView` navigation shell, initial Library screen, and persistent schema-versioned JSON storage for `MinecraftInstance`.

---

### In-Scope Deliverables (Implement These Only)

1. **Repository & Project Configuration**
   - `.gitignore` tailored for SwiftPM, Xcode (`DerivedData`, `xcuserdata`), macOS (`.DS_Store`), and test artifacts.
   - `BlocksmithCore/Package.swift` (`swift-tools-version: 6.0`, platforms `[.macOS(.v14)]`, Swift 6 strict concurrency).
   - `Blocksmith.xcodeproj` containing macOS app target **`Blocksmith`** (App Sandbox **disabled** per ADR-001, deployment target macOS 14.0, Apple Silicon `arm64` supported) linked against `BlocksmithCore`.
   - `.github/workflows/ci.yml` running on an Apple Silicon macOS runner (`swift build`, `swift test`, and `xcodebuild` app build/test).

2. **`BlocksmithCore` Targets & Boundaries**
   - **`BlocksmithDomain`** (imports `Foundation` only):
     - `MinecraftInstance` (`schemaVersion = 1`, `id`, `name`, `gameVersion`, `loader`, `javaPath`, `minimumMemoryMB`, `maximumMemoryMB`, `jvmArguments`, `gameArguments`, `relativeGameDirectory`, `iconName`, `createdAt`, `lastPlayedAt`)
     - `LoaderConfiguration` (`LoaderType`: `vanilla`, `fabric`, `forge`, `neoforge`, `quilt`; `version: String`)
     - `LauncherSettings` (`schemaVersion = 1` defaults matching `DATA_FORMAT.md`)
     - `InstanceError`, `StorageError` (`Error, Sendable, Equatable, LocalizedError`)
     - Protocols: `InstanceRepository`, `SettingsRepository`, `AppLogging`
     - Validation helpers (non-empty name, `minimumMemoryMB <= maximumMemoryMB`, `relativeGameDirectory` must not contain `..` or be absolute).
   - **`BlocksmithApplication`** (imports `Foundation`, `BlocksmithDomain` only):
     - `InstanceCoordinating` protocol + `InstanceCoordinator` (`listInstances`, `createInstance`, `deleteInstance`, `seedSampleInstanceIfEmpty` or explicit sample creation helper).
   - **`BlocksmithInfrastructure`** (imports `Foundation`, `OSLog`, `BlocksmithDomain` only):
     - `StoragePaths` resolving `~/Library/Application Support/Blocksmith/` (with injectable base `URL` for tests).
     - `FileInstanceRepository` (`actor`) reading/writing `instances/<id>/instance.json` atomically (`replaceItemAt`), creating `minecraft/{mods,config,saves,resourcepacks,shaderpacks}`, and enforcing `schemaVersion` forward-compatibility guard.
     - `FileSettingsRepository` (`actor`) reading/writing `config/settings.json` atomically.
     - `OSLogLogger` (`Sendable`) wrapping `Logger(subsystem: "com.blocksmith.launcher", category: ...)`.

3. **`BlocksmithApp` Presentation & Composition Root**
   - `AppDependencies.swift`: constructs `StoragePaths`, `OSLogLogger`, `FileInstanceRepository`, `FileSettingsRepository`, and `InstanceCoordinator` (the **only** file in `BlocksmithApp` importing `BlocksmithInfrastructure`).
   - `BlocksmithApp.swift`: `@main` `App` with `WindowGroup` (`.defaultSize(width: 1100, height: 720)`) and `Settings` scene (`SettingsView()`).
   - `AppState.swift`: `@MainActor @Observable` sidebar selection state (`Library: All / Vanilla / Modded / Modpacks`, `Downloads`, `Accounts`, `Mods`).
   - `RootView.swift`: `NavigationSplitView` sidebar + detail switcher.
   - `Features/Library/LibraryView.swift` & `LibraryViewModel.swift`: loads persisted instances asynchronously, displays them cleanly (empty state + sample/create local instance button for M1 testing), supports delete with confirmation.
   - `Features/Settings/SettingsView.swift`: clean macOS tabbed Settings skeleton (General, Storage path display).
   - Placeholder detail views for `Downloads`, `Accounts`, and `Mods` stating they arrive in upcoming milestones.

4. **Unit & Filesystem Tests**
   - `BlocksmithDomainTests`: `MinecraftInstance` `Codable` round-trip, validation errors (memory range, empty name, invalid `relativeGameDirectory`).
   - `BlocksmithApplicationTests`: `InstanceCoordinator` tests using an in-memory mock `InstanceRepository`.
   - `BlocksmithInfrastructureTests`: `FileInstanceRepository` & `FileSettingsRepository` tests in isolated `temporaryDirectory` verifying atomic persistence, directory creation, and `unsupportedSchemaVersion` rejection.

---

### Explicit Non-Goals (DO NOT Implement in M1)
- Do **NOT** implement Mojang API calls, `version_manifest_v2.json` parsing, or version inheritance (M3).
- Do **NOT** implement the `DownloadEngine` or file downloading (M4).
- Do **NOT** implement `/usr/libexec/java_home` detection, `LaunchArgumentBuilder`, `Process` execution, or live `ConsoleView` streaming (M5).
- Do **NOT** implement Microsoft OAuth / Xbox / Keychain auth (M7).
- Do **NOT** implement Fabric/Forge/NeoForge/Quilt installers, Modrinth/CurseForge clients, or modpack ZIP importing (M8–M10).
- Do **NOT** add any third-party Swift Package dependencies.

---

### Architecture Rules to Enforce
- `SwiftUI` must **never** be imported anywhere inside `BlocksmithCore`.
- `BlocksmithApp/Features/*` must **never** import `BlocksmithInfrastructure` or call `FileManager` directly.
- Swift 6 strict concurrency must pass with **zero warnings**.
- Every persistent write must be atomic and use `schemaVersion: 1`.

---

### Verification & Acceptance Criteria

Before finishing, run and verify all of the following on Apple Silicon:
1. `swift build --package-path BlocksmithCore` exits `0` with zero warnings.
2. `swift test --package-path BlocksmithCore` passes all domain, application, and filesystem repository tests with zero skipped tests.
3. `xcodebuild build -project Blocksmith.xcodeproj -scheme Blocksmith -destination 'platform=macOS,arch=arm64'` succeeds with zero errors.
4. Launching the built `Blocksmith.app` opens a native `NavigationSplitView` window, allows creating/persisting an instance to `~/Library/Application Support/Blocksmith/instances/`, and reloads that instance on relaunch.
