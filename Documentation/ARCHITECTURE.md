# Blocksmith Architecture Specification

**Version:** 1.0  
**Date:** 2026-11-30  
**Target Platform:** macOS 14.0+ (Sonoma), Apple Silicon (`arm64`) first  
**Language & UI:** Swift 6 (strict concurrency), SwiftUI, Observation (`@Observable`)

---

## 1. System Overview & Design Goals

Blocksmith is a native macOS Minecraft launcher inspired by the functional depth of Prism Launcher while adhering strictly to Apple Human Interface Guidelines and native macOS idioms.

### Core Design Goals

1. **Modular Monolith:** All launcher subsystems run in a single native process with compiler-enforced module boundaries rather than separate microservices or helper daemons. This minimizes operational complexity while keeping the core engine (`BlocksmithCore`) reusable by a future CLI target.
2. **Apple Silicon First:** Prioritize native `arm64` (`osx-arm64`) Java runtimes and LWJGL native libraries while cleanly handling Rosetta 2 fallback metadata for older Minecraft versions that lack native ARM64 builds.
3. **Strict UI / Engine Separation:** SwiftUI views and `@Observable` ViewModels never download Minecraft files, inspect `FileManager` directly, or spawn `java` processes.
4. **Shared Cache, Independent Instances:** Worlds, mods, resource packs, shader packs, and configs stay isolated per instance; downloaded client JARs, libraries, assets, and version manifests are deduplicated in a shared store.
5. **Direct Distribution (Non-Sandboxed):** Because discovering system JDKs via `/usr/libexec/java_home` and executing user-installed `java` binaries in `/Library/Java/JavaVirtualMachines/` conflicts with App Sandbox constraints, Blocksmith targets direct distribution (Developer ID signing + Apple Notarization) with App Sandbox disabled.

---

## 2. Layered Architecture & Dependency Direction

Blocksmith separates presentation (`BlocksmithApp`) from core launcher logic (`BlocksmithCore`) using a clean dependency rule: **dependencies always point inward toward `BlocksmithDomain`**.

```mermaid
flowchart TD
    App["BlocksmithApp (Composition Root / AppDependencies)"]
    UI["Presentation Layer (SwiftUI Views + @Observable ViewModels)"]
    AppLayer["BlocksmithApplication (Coordinators & Use Cases)"]
    Domain["BlocksmithDomain (Models, Rules, Errors, Protocols)"]
    Infra["BlocksmithInfrastructure (Mojang/Fabric Clients, URLSession, FileSystem, java_home, Process, Keychain, OSLog)"]

    App --> UI
    App --> AppLayer
    App --> Infra
    UI --> AppLayer
    UI --> Domain
    AppLayer --> Domain
    Infra --> Domain
```

### Swift Package Target Strategy (`BlocksmithCore`)

In v1, `BlocksmithCore` defines **three library targets** so the Swift compiler physically enforces architectural boundaries without creating excessive target overhead:

| Target | Allowed Imports | Forbidden Imports | Responsibility |
| --- | --- | --- | --- |
| `BlocksmithDomain` | `Foundation` only | `SwiftUI`, `AppKit`, `Combine`, `OSLog`, `Security`, networking/process APIs | Pure domain models (`Sendable`), validation rules, error enums, and service/repository protocols |
| `BlocksmithApplication` | `Foundation`, `BlocksmithDomain` | `SwiftUI`, `AppKit`, `BlocksmithInfrastructure` | Use cases and coordinators orchestrating domain protocols (`LaunchInstanceUseCase`, `InstanceCoordinator`, etc.) |
| `BlocksmithInfrastructure` | `Foundation`, `CryptoKit`, `Security`, `OSLog`, `BlocksmithDomain` | `SwiftUI`, `AppKit`, `BlocksmithApplication` | Concrete implementations: `URLSession` download engine, JSON persistence, Mojang/Fabric API clients, `java_home`, `Process` runner, Keychain/OAuth |
| `BlocksmithApp` (Xcode App) | `SwiftUI`, `Observation`, `BlocksmithDomain`, `BlocksmithApplication`, (`BlocksmithInfrastructure` in `AppDependencies` only) | Direct `FileManager` / `URLSession` / `Process` calls inside Views or ViewModels | App lifecycle, `NavigationSplitView` shell, ViewModels, `AppDependencies` composition root |

> **Evolution Path:** Each logical domain inside `BlocksmithDomain` and `BlocksmithInfrastructure` is organized into dedicated folders (`Instances/`, `Minecraft/`, `Downloads/`, `Runtime/`, `Launch/`, `Loaders/`, `Authentication/`, `Mods/`, `Modpacks/`, `Storage/`). When a subsystem grows large enough to justify an independent compile unit (for example, `Modpacks` or `Loaders`), it can be extracted into its own SwiftPM target without changing callers.

---

## 3. Functional Boundaries: Instance-Specific vs. Globally Shared

A core invariant of Blocksmith is avoiding duplication of heavy immutable artifacts while preserving complete isolation of user gameplay state.

| Instance-Specific (`instances/<id>/`) | Globally Shared (`~/Library/Application Support/Blocksmith/`) |
| --- | --- |
| Minecraft version & loader selection | Download cache (`cache/`) |
| `mods/`, `config/`, `saves/`, `resourcepacks/`, `shaderpacks/` | Minecraft assets (`assets/indexes/`, `assets/objects/`) |
| Per-instance Java executable override (optional) | Common Java libraries (`libraries/`) |
| Per-instance min/max RAM allocation | Version metadata & client JARs (`versions/`) |
| Per-instance JVM & game arguments | Account profiles (`config/accounts.json`) & Keychain tokens |
| Instance metadata (`instance.json`, `metadata/`) | Global Java detection & launcher preferences (`config/settings.json`) |
| Instance icon & play timestamps | Shared download service & launcher logs (`logs/`) |

---

## 4. Module Responsibilities

| Module | Layer / Target | Responsibility |
| --- | --- | --- |
| `App` | `BlocksmithApp` | `@main` entry point, window scenes (`WindowGroup`, `Settings`), `AppDependencies` DI container |
| `Features` | `BlocksmithApp` | SwiftUI screens (`Library`, `InstanceEditor`, `Downloads`, `Console`, `Accounts`, `Settings`) and `@MainActor @Observable` ViewModels |
| `Application` | `BlocksmithApplication` | Coordinators (`InstanceCoordinator`, `InstallationCoordinator`, `LaunchCoordinator`, `AccountCoordinator`, `ModCoordinator`, `ModpackCoordinator`) and use cases |
| `Minecraft` | `Domain` + `Infrastructure` | Mojang `version_manifest_v2.json` client, version JSON parsing, `inheritsFrom` merging, OS/arch rule evaluation |
| `Instances` | `Domain` + `Infrastructure` | `MinecraftInstance` entity, validation, CRUD, cloning, import/export |
| `Loaders` | `Domain` + `Infrastructure` | `ModLoaderInstalling` protocol, `ModLoaderRegistry`, Vanilla, Fabric, Forge, NeoForge, and Quilt adapters |
| `Downloads` | `Domain` + `Infrastructure` | `Downloading` protocol, bounded concurrent `URLSession` download queue, retry with exponential backoff, SHA-1 checks |
| `Runtime` | `Domain` + `Infrastructure` | `/usr/libexec/java_home -V` discovery, `java -version` inspection, architecture detection, Mojang Java compatibility matching |
| `Launch` | `Domain` + `Infrastructure` | JVM & game argument builder, placeholder substitution, `Foundation.Process` execution, live `stdout`/`stderr` streaming, exit monitoring |
| `Authentication` | `Domain` + `Infrastructure` | `MinecraftAuthenticating` protocol, Microsoft OAuth + PKCE, Xbox Live, XSTS, Minecraft Services, Keychain persistence |
| `Modpacks` | `Domain` + `Infrastructure` | `ModpackProvider` protocol, Modrinth `.mrpack`, CurseForge, local ZIP, and Prism/MultiMC instance import |
| `Mods` | `Domain` + `Infrastructure` | Modrinth and CurseForge individual mod search, version resolution, dependency matching, pack management |
| `Storage` | `Domain` + `Infrastructure` | Application Support path resolution, schema-versioned atomic JSON repositories, staging directory lifecycle, `OSLog` wrapper |

---

## 5. Core Subsystem Designs & Pipelines

### 5.1 Installation Pipeline

The installation engine resolves dependencies dynamically from Mojang (and optional loader) metadata rather than relying on hardcoded artifact lists. Every installation runs through seven deterministic stages:

```mermaid
flowchart LR
    S1["1. Resolve Version"] --> S2["2. Resolve Inheritance"]
    S2 --> S3["3. Resolve Libraries & Natives"]
    S3 --> S4["4. Download Artifacts"]
    S4 --> S5["5. Verify SHA-1 & Size"]
    S5 --> S6["6. Prepare Instance Directories"]
    S6 --> S7["7. Commit Staged Metadata"]
```

1. **Resolve Version:** Fetch `version_manifest_v2.json`, locate the target version entry, verify/cache its SHA-1, and fetch `<version>.json`.
2. **Resolve Inheritance:** If `inheritsFrom` is present (e.g., Fabric or Forge profile), recursively load parent version metadata, merge `libraries` (child prepended/deduplicated by Maven coordinate), merge `arguments`, and take the child's `mainClass`.
3. **Resolve Libraries & Natives:** Evaluate each library's `rules` against macOS (`os.name == "osx"`) and host architecture (`os.arch == "arm64"`, or Rosetta fallback when no `arm64` native exists). Build the exact list of required `DownloadRequest` items (client JAR, libraries, natives, asset index, and asset objects).
4. **Download Files:** Submit requests to `Downloading` with bounded concurrency, progress aggregation (`DownloadProgress`), and cooperative `Task` cancellation.
5. **Verify Integrity:** Validate SHA-1 (via `CryptoKit.Insecure.SHA1`) and byte size on every downloaded file before moving it out of temporary storage. Note: `Insecure.SHA1` is used strictly for verifying Mojang/Modrinth/CurseForge integrity digests as specified by upstream metadata, not for cryptographic security.
6. **Prepare Instance:** Create `minecraft/{mods,config,saves,resourcepacks,shaderpacks}` and extract any legacy native `.dylib` artifacts into the instance's runtime natives directory inside `staging/<operation-id>/`.
7. **Mark Installation Ready:** Atomically move staged metadata and `instance.json` into place only after all prior stages succeed. If cancelled or failed at any stage, shared verified cache objects remain valid while the incomplete staging folder is cleaned up.

### 5.2 Download Engine

The download engine is an infrastructure actor conforming to `Downloading`:

- **Concurrency Control:** Configurable maximum concurrent transfers (default `8`, user-adjustable in Settings) enforced inside an actor-managed queue using Swift Concurrency `TaskGroup`.
- **Cache Short-Circuit:** Before opening a network connection, verify whether the destination path already exists with a matching SHA-1 hash and expected byte size.
- **Temporary Files & Atomic Replacement:** Stream downloads to `<storageRoot>/staging/<transfer-uuid>.part`, compute SHA-1 + size, and atomically move into the final destination (`cache/`, `libraries/`, `assets/objects/`, `versions/`).
- **Retry Policy:** Transient network errors (`URLError.timedOut`, `networkConnectionLost`, HTTP `429` / `5xx`) retry up to 3 times with exponential backoff + jitter (respecting `Retry-After` if provided). Checksum mismatches retry once before failing with `DownloadError.checksumMismatch`.
- **In-Flight Deduplication:** Concurrent requests for the same destination share one transfer. The transfer removes itself from the in-flight table the moment it finishes, so a later retry or mirror fallback for the same destination always performs a fresh network request. A cancelled caller stops waiting immediately; the shared transfer is cancelled only when no caller is left waiting for it.
- **Progress & Cancellation:** Publishes `AsyncStream<DownloadBatchProgress>` for UI binding and responds immediately to `Task.cancel()`.

### 5.3 Java Runtime Resolver

Blocksmith never bundles or downloads JDKs. It discovers system-installed runtimes and matches them against version metadata:

1. **Discovery:** Execute `/usr/libexec/java_home -V` (capturing `stderr`, where `java_home` prints its runtime table) and inspect any user-configured manual Java executable path.
2. **Probing:** For each candidate executable (`<home>/bin/java`), run `java -version` (also on `stderr`) and inspect architecture (`lipo -archs` or Mach-O header check) to record `majorVersion`, `vendor`, `architecture` (`arm64` vs `x86_64`), and executability.
3. **Compatibility Matching:** Read `javaVersion.majorVersion` from the resolved Mojang version JSON (falling back to generation heuristics only when absent: `< 1.18` -> Java 8, `1.18–1.20.4` -> Java 17, `1.20.5+` -> Java 21). **Never blindly pick the newest installed Java**; e.g., Minecraft 1.16.5 requires Java 8, whereas 1.21.x requires Java 21.
4. **Priority Order:** Instance-level `javaPath` override (validated for compatibility/executability, warning or failing clearly if incompatible) -> global compatible `arm64` runtime matching exact required major version -> compatible `x86_64` runtime via Rosetta 2 (if available).

### 5.4 Launch Pipeline

When the user clicks **Play**, `LaunchCoordinator` executes `LaunchInstanceUseCase`:

```mermaid
sequenceDiagram
    participant UI as LibraryView / ViewModel
    participant UC as LaunchInstanceUseCase
    participant Java as JavaRuntimeResolving
    participant MC as VersionResolver
    participant Args as LaunchArgumentBuilder
    participant Proc as JavaProcessManaging

    UI->>UC: launch(instanceId)
    UC->>UC: ValidateInstance (exists, not already running, gameVersion set)
    UC->>Java: resolveRuntime(for: instance, requiredMajorVersion)
    Java-->>UC: JavaRuntime (executableURL, version, arch)
    UC->>MC: prepareLaunchArtifacts(for: instance)
    MC-->>UC: ResolvedLaunchProfile (mainClass, classpath, nativesDir, arguments)
    UC->>Args: buildArguments(profile, instance, account, runtime)
    Args-->>UC: LaunchCommand (executableURL, jvmArgs + mainClass + gameArgs)
    UC->>Proc: start(command, workingDirectory: instance.gameDirectory)
    Proc-->>UI: AsyncStream<ProcessOutputEvent> (stdout, stderr, exitStatus)
```

#### Argument Builder Rules

- **Mojang Rule Evaluation:** Evaluate `arguments.jvm` and `arguments.game` entries (plus legacy `minecraftArguments` string splitting for pre-1.13 versions) against `os.name == "osx"`, `os.arch == "arm64"`, and active feature flags (e.g., `has_custom_resolution`, `is_demo_user`).
- **Variable Substitution:** Replace `${auth_player_name}`, `${version_name}`, `${game_directory}`, `${assets_root}`, `${assets_index_name}`, `${auth_uuid}`, `${auth_access_token}`, `${user_type}`, `${version_type}`, `${natives_directory}`, `${launcher_name}`, `${launcher_version}`, `${classpath}`, `${resolution_width}`, `${resolution_height}` cleanly using typed context values.
- **Process Safety:** Pass `executableURL` and `[String]` arguments directly to `Foundation.Process`. **Never** pass shell-interpolated command strings through `/bin/sh -c`.
- **Process Monitoring & Crash Detection:** Capture `stdout` and `stderr` asynchronously via `Pipe.fileHandleForReading`, attach timestamps, forward lines to the Console stream and per-instance log file, and on non-zero exit inspect `<gameDirectory>/crash-reports/` for newly written crash reports.

### 5.5 Mod Loader Plugin Architecture

Each mod loader implements `ModLoaderInstalling` and registers in `ModLoaderRegistry`:

- `VanillaInstaller` (identity / baseline Mojang profile)
- `FabricInstaller` (**first loader implemented** — consumes Fabric Meta v2 JSON endpoints returning launcher-ready inherited profiles)
- `ForgeInstaller` & `NeoForgeInstaller` (separate adapters due to installer processor / metadata differences). Because installer processors run as code, the installer JAR must match the `.sha1` published beside it on the Maven repository before it is extracted (missing or malformed checksums fail closed), and every processor `outputs` entry is checked against its declared SHA-1 after the processor exits. Output paths must resolve inside the libraries or extracted installer directory, and their hashes must be valid SHA-1 digests.
- `QuiltInstaller` (Quilt Meta adapter)

### 5.6 Mod & Modpack Provider Architecture

- `ModpackProvider` protocol abstracts search, version lookup, and archive download across **Modrinth** (`.mrpack`), **CurseForge**, **local ZIP archives**, and **Prism/MultiMC instance archives**.
- Individual mod management prioritizes **Modrinth** first, followed by **CurseForge**.
- Provider API keys (e.g., CurseForge) are never embedded as unencrypted secrets in public client binaries without following provider terms and build configuration rules; downloaded archives and mod JARs must pass hash verification before extraction or placement into `mods/`.
- `.mrpack` file downloads follow the Modrinth format specification: only HTTPS URLs on `cdn.modrinth.com`, `github.com`, `raw.githubusercontent.com`, and `gitlab.com` are used (no embedded credentials, no port other than 443), and every file must declare a `sha1` or `sha512` hash.

### 5.6.1 Metadata Path Safety

Version, loader, and asset metadata are treated as untrusted input wherever they become file paths. `MinecraftVersionMerger` rejects library and native `path` values that are absolute or contain `..`/backslashes, and version or asset index IDs that are not a single path component (`MinecraftError.unsafeArtifactPath`). Asset object hashes must decode as 40-character hex SHA-1 digests. Forge processor tokens relative to the installer (`/...`) are validated the same way.

### 5.7 Authentication & Security Architecture

Authentication is isolated behind `MinecraftAuthenticating` in `BlocksmithInfrastructure`:

1. **Microsoft Identity OAuth 2.0 + PKCE:** Launch `ASWebAuthenticationSession` (system browser flow) with a native macOS redirect URI, cryptographically random `state`, and `S256` PKCE verifier.
2. **Xbox Live User Authenticate:** Exchange Microsoft OAuth access token for Xbox Live token (`user.auth.xboxlive.com`).
3. **XSTS Token Exchange:** Exchange XBL token for XSTS token (`xsts.auth.xboxlive.com`) with explicit handling of Xbox account error codes (no Xbox profile, underage account, region restriction).
4. **Minecraft Services Auth:** Exchange XSTS token + user hash for a Minecraft access token (`api.minecraftservices.com`).
5. **Profile & Entitlement Check:** Verify game ownership (`entitlements/mcstore`) and fetch UUID + username (`minecraft/profile`).
6. **Token Storage & Logging Invariants:** Access/refresh tokens live **only** in macOS Keychain (`Security.framework`), are never written to `accounts.json` or `instance.json`, and are strictly redacted from `OSLog` and Console logs.

### 5.8 Native SwiftUI Presentation Architecture

`BlocksmithApp` uses macOS-idiomatic SwiftUI scenes and navigation:

- **`NavigationSplitView`** persistent sidebar:
  - **Library:** All Instances, Vanilla, Modded, Modpacks
  - **Downloads**
  - **Accounts**
  - **Mods**
  - **Settings** (also exposed via the native macOS `Settings` scene `⌘,`: General, Minecraft, Java, Downloads, Storage)
- **Main Views:**
  - `LibraryView`: Grid & list toggle, search/filter, instance cards, native context menus (Play, Edit, Open Folder, Clone, Export, Delete), drag-and-drop `.mrpack`/ZIP import.
  - `InstanceEditorView`: Tabbed/grouped inspector (General, Version & Loader, Java & Memory, Arguments, Mods/Resource Packs/Shader Packs).
  - `DownloadsView`: Overall batch progress, per-file rows, retry/cancel controls.
  - `ConsoleView`: Live `stdout`/`stderr` stream, level/text search, copy/export, crash report quick-open.
- **State Management:** `@MainActor @Observable` ViewModels inject use cases/coordinators from `AppDependencies` (never touching infrastructure concrete types directly).

---

## 6. Core Swift 6 Protocol & Model Contracts

The snippets below define the canonical contracts for `BlocksmithDomain`. Exact implementations live in `BlocksmithCore/Sources/BlocksmithDomain/`.

```swift
import Foundation

public struct MinecraftInstance: Codable, Identifiable, Sendable, Equatable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let id: UUID
    public var name: String
    public var gameVersion: String
    public var loader: LoaderConfiguration?
    public var javaPath: URL?
    public var minimumMemoryMB: Int
    public var maximumMemoryMB: Int
    public var jvmArguments: [String]
    public var gameArguments: [String]
    public var relativeGameDirectory: String
    public var iconName: String?
    public let createdAt: Date
    public var lastPlayedAt: Date?
}

public struct LoaderConfiguration: Codable, Sendable, Equatable {
    public enum LoaderType: String, Codable, Sendable, CaseIterable {
        case vanilla
        case fabric
        case forge
        case neoforge
        case quilt
    }

    public var type: LoaderType
    public var version: String
}

public protocol InstanceRepository: Sendable {
    func listInstances() async throws -> [MinecraftInstance]
    func loadInstance(id: UUID) async throws -> MinecraftInstance
    func saveInstance(_ instance: MinecraftInstance) async throws
    func deleteInstance(id: UUID) async throws
    func gameDirectoryURL(for instance: MinecraftInstance) -> URL
}

public protocol Downloading: Sendable {
    func download(_ request: DownloadRequest) async throws -> DownloadResult
    func downloadBatch(
        _ requests: [DownloadRequest],
        maxConcurrent: Int
    ) -> AsyncThrowingStream<DownloadBatchEvent, Error>
}

public protocol ModLoaderInstalling: Sendable {
    var loaderType: LoaderConfiguration.LoaderType { get }
    func availableVersions(for minecraftVersion: String) async throws -> [LoaderVersion]
    func install(into instance: MinecraftInstance, version: String) async throws
}

public protocol ModpackProvider: Sendable {
    func search(query: String) async throws -> [Modpack]
    func getVersions(for modpack: Modpack) async throws -> [ModpackVersion]
    func download(_ version: ModpackVersion) async throws -> URL
}

public protocol MinecraftAuthenticating: Sendable {
    func signIn() async throws -> MinecraftAccount
    func refreshToken(for accountID: UUID) async throws -> MinecraftAccount
    func signOut(accountID: UUID) async throws
}

public protocol JavaRuntimeResolving: Sendable {
    func discoverRuntimes() async throws -> [JavaRuntime]
    func resolveRuntime(
        requiredMajorVersion: Int,
        overridePath: URL?
    ) async throws -> JavaRuntime
}
```

---

## 7. Swift 6 Concurrency Architecture

- **Strict Concurrency Mode:** Enabled (`SwiftLanguageMode.v6`) across all `BlocksmithCore` targets and `BlocksmithApp`.
- **Sendable Domain Models:** All models, requests, results, progress events, and error types crossing actor or task boundaries conform to `Sendable` as immutable structs or enums.
- **Actors for Shared Mutable State:**
  - `DownloadEngine` (actor): serializes active download tracking, concurrency slot allocation, and cache write coordination.
  - `ProcessRegistry` (actor): tracks currently running instance processes by `UUID` so UI state, console streaming, and delete guards stay race-free.
  - `FileInstanceRepository` (actor): serializes per-instance disk writes and schema migrations.
- **`@MainActor` Presentation State:** All ViewModels and `AppState` are annotated `@MainActor @Observable`.
- **Cooperative Cancellation:** Long-running operations (`InstallationCoordinator`, `Downloading`) propagate `Task` cancellation and clean up temporary staging files on `CancellationError`.

---

## 8. Enforced Architecture Rules

Every PR and AI coding prompt must preserve these non-negotiable invariants:

1. **No business logic in SwiftUI views.** Views render state and forward intents to ViewModels.
2. **No `FileManager` in ViewModels.** All filesystem operations go through `InstanceRepository` or storage coordinators.
3. **No `SwiftUI` in `BlocksmithCore`.** `BlocksmithDomain`, `BlocksmithApplication`, and `BlocksmithInfrastructure` must compile headless (for future CLI reuse and Linux/headless unit testing where applicable).
4. **All network and disk I/O is asynchronous.** Never block the main actor with synchronous file enumeration, JSON decoding of large manifests, or subprocess waits.
5. **Downloaded files are verified before use.** Check SHA-1 (and size when provided) in staging before committing to shared cache or instance directories.
6. **Every installation supports progress and cancellation.**
7. **External processes use argument arrays only.** Never invoke `/bin/sh -c` with concatenated user or metadata strings.
8. **Secrets never hit disk JSON or logs.** Access tokens and refresh tokens belong exclusively in macOS Keychain.

---

## 9. Edge-Case Resilience Matrix

| Edge Case | Architectural Mitigation |
| --- | --- |
| **1. Installation interrupted halfway** | Downloads stage in `staging/<operation-id>/` and shared verified files live in `cache/`/`libraries/`/`assets/`. `instance.json` is written last; abandoned `staging/` directories are garbage-collected on next startup, and re-running installation resumes from already-verified cache files. |
| **2. Downloaded JAR fails SHA-1 verification** | `DownloadEngine` verifies SHA-1 on the `.part` file before moving it. On mismatch, the `.part` file is deleted, retried once, and if still invalid raises `DownloadError.checksumMismatch` — corrupted artifacts never enter `libraries/` or `versions/`. |
| **3. Java executable disappears after config** | `LaunchInstanceUseCase` re-validates `FileManager.isExecutableFile(atPath:)` at launch time (not just at edit time) and surfaces a structured error offering to open Java Settings or fall back to auto-detection. |
| **4. Selected Java version is incompatible** | `JavaRuntimeResolver` compares detected `majorVersion` against Mojang metadata's `javaVersion.majorVersion` and blocks/warns before spawning `java`, preventing cryptic `UnsupportedClassVersionError` crashes. |
| **5. Two instances installed simultaneously** | Shared cache paths use actor-coordinated in-flight deduplication keyed by destination URL/SHA-1 so two concurrent installs do not corrupt or double-download the same library or asset object. |
| **6. User closes Blocksmith during active download** | `AppState` tracks active tasks; window/app termination prompts the user if an installation is running and cancels `Task` handles cleanly so `.part` and `staging/` files do not corrupt committed state. |
| **7. Minecraft crashes (non-zero exit)** | `JavaProcessManager` captures exit status, preserves `stdout`/`stderr` buffer, detects new files in `minecraft/crash-reports/`, and presents a non-destructive crash banner in Console/Library. Process supervision (log writing, exit detection, unregistering) continues even when the Console stops listening, for example after another instance is launched. The live event stream buffers at most 10,000 undelivered events (oldest dropped first); the log file always keeps every line. |
| **8. User deletes an instance while running** | `InstanceCoordinator.deleteInstance(id:)` checks `ProcessRegistry.isRunning(id)` and blocks deletion with a clear error (requiring the user to stop the running game first). |
| **9. Invalid or corrupt mod loader metadata** | `ModLoaderInstalling` validates JSON schema, required `mainClass`, and `inheritsFrom` target existence in memory before touching `instance.json` or `metadata/`. |
