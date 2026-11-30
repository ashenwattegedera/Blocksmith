# Blocksmith Coding Conventions & Engineering Rules

**Version:** 1.0  
**Date:** 2026-11-30  
**Applies to:** `BlocksmithApp` and `BlocksmithCore` (all targets)

---

## 1. Swift 6 & Strict Concurrency Standards

Blocksmith compiles under **Swift 6 language mode** with complete concurrency checking enabled from day one.

- **Value Types & `Sendable`:** Domain models, configuration structs, errors, requests, and progress events must be immutable `struct` or `enum` types conforming to `Sendable`.
- **Actors for Shared Mutable State:** Use `actor` for stateful infrastructure/application coordinators (download queues, active process registries, file repository locks). Never protect mutable shared state with ad-hoc `DispatchQueue` locks unless wrapping an OS callback where an `actor` cannot be used directly.
- **`@MainActor` for Presentation:** Every ViewModel, `AppState`, and UI-facing observable store must be marked `@MainActor`.
- **No Unjustified `@unchecked Sendable`:** `@unchecked Sendable` is forbidden in `BlocksmithDomain` and `BlocksmithApplication`. If required in `BlocksmithInfrastructure` to bridge Foundation callbacks, document the exact thread-safety invariant in a comment right above the conformance.
- **Cooperative Cancellation:** Every long-running `async` loop (`Downloading`, `InstallationCoordinator`, archive extraction) must check `try Task.checkCancellation()` and release temporary files on `CancellationError`.

---

## 2. Module Boundary & Import Rules

| Target | Permitted Imports | Strictly Forbidden |
| --- | --- | --- |
| `BlocksmithDomain` | `Foundation` | `SwiftUI`, `AppKit`, `Combine`, `OSLog`, `Security`, `CryptoKit` |
| `BlocksmithApplication` | `Foundation`, `BlocksmithDomain` | `SwiftUI`, `AppKit`, `BlocksmithInfrastructure` |
| `BlocksmithInfrastructure` | `Foundation`, `CryptoKit`, `Security`, `OSLog`, `AuthenticationServices`, `BlocksmithDomain` | `SwiftUI`, `AppKit` (except if strictly needed in auth presentation anchor, isolated in one file), `BlocksmithApplication` |
| `BlocksmithApp/Features/*` | `SwiftUI`, `Observation`, `BlocksmithDomain`, `BlocksmithApplication` | `BlocksmithInfrastructure`, direct `FileManager`, direct `URLSession`, direct `Process` |
| `BlocksmithApp/AppDependencies.swift` | `SwiftUI`, `BlocksmithDomain`, `BlocksmithApplication`, `BlocksmithInfrastructure` | Business logic |

---

## 3. SwiftUI & MVVM Conventions

### ViewModels

- Use `@MainActor @Observable final class <Feature>ViewModel`.
- Inject domain/application use cases or coordinators via `init(...)` — never instantiate infrastructure services inside a ViewModel or View.
- Expose clean presentation state (`private(set) var` properties) and explicit user-facing error values rather than silently catching errors.

```swift
@MainActor
@Observable
final class LibraryViewModel {
    private(set) var instances: [MinecraftInstance] = []
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    private let instanceCoordinator: InstanceCoordinating

    init(instanceCoordinator: InstanceCoordinating) {
        self.instanceCoordinator = instanceCoordinator
    }

    func loadInstances() async {
        isLoading = true
        defer { isLoading = false }
        do {
            instances = try await instanceCoordinator.listInstances()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
```

### SwiftUI Views

- Keep views small, composable, and declarative. Extract subviews (`InstanceCard`, `InstanceGrid`, `InstanceContextMenu`) instead of building monolithic multi-hundred-line files.
- Prefer native macOS patterns: `NavigationSplitView`, `ToolbarItem`, `Settings` scene, native `.sheet` / `.confirmationDialog`, SF Symbols, `.keyboardShortcut(...)`, and `.onDrop(...)` / `.dropDestination(...)`.
- Never place file I/O, JSON encoding/decoding, or process spawning in `.task { ... }` blocks inside views.

---

## 4. Error Handling & Domain Error Design

- Define domain-specific error enums in `BlocksmithDomain` conforming to `Error, Sendable, Equatable, LocalizedError`:
  - `InstanceError` (`notFound`, `duplicateName`, `invalidMemoryRange`, `instanceCurrentlyRunning`, `invalidRelativePath`)
  - `StorageError` (`corruptJSON`, `unsupportedSchemaVersion`, `ioFailure`)
  - `DownloadError` (`httpStatus`, `checksumMismatch`, `cancelled`, `invalidURL`)
  - `RuntimeError` (`noCompatibleJava`, `executableNotFound`, `incompatibleVersion`)
  - `LaunchError` (`missingMainClass`, `processSpawnFailed`, `nonZeroExit`)
  - `AuthError` (`cancelled`, `noXboxAccount`, `underageAccount`, `noMinecraftEntitlement`, `tokenExpired`)
- Wrap low-level `CocoaError` / `URLError` / `DecodingError` inside infrastructure adapters into domain errors with actionable `errorDescription` messages.
- Never silently ignore thrown errors with `try?` unless failure is explicitly benign and documented (for example, best-effort cleanup of an already-deleted temp file).

---

## 5. Security & Process Safety Rules

1. **Process Execution:** Always construct `Foundation.Process` with `executableURL` and `arguments: [String]`. Never pass shell strings to `/bin/sh -c` or `/bin/zsh -c`.
2. **Credentials & Tokens:**
   - Never store OAuth, Xbox, XSTS, or Minecraft access tokens in `instance.json`, `settings.json`, `accounts.json`, or `UserDefaults`.
   - Store tokens exclusively in macOS Keychain (`com.blocksmith.launcher.auth`).
   - Never embed confidential client secrets in client code.
3. **Integrity & Archive Extraction:**
   - Verify SHA-1 (and byte size when supplied) before moving downloaded binaries out of `staging/`.
   - Validate archive entry paths during ZIP/`.mrpack` extraction to reject `..` traversal or absolute paths (Zip-slip protection).

---

## 6. Logging Standards (`OSLog`)

- Use Apple's `OSLog` (`Logger(subsystem: "com.blocksmith.launcher", category: "<Module>")`) via a lightweight logging protocol or infrastructure helper.
- Never use `print()` in production code.
- Always mark user paths, instance names, and usernames as `privacy: .private` when appropriate; **never log access tokens, authorization codes, PKCE verifiers, or raw HTTP `Authorization` headers** (even at `.debug` level).

---

## 7. Naming, Structure & Documentation Comments

- **Files:** One primary type per file, matching the type name (`MinecraftInstance.swift`, `LibraryViewModel.swift`).
- **Protocols:** Name capabilities using `-ing` or `-able` (`Downloading`, `ModLoaderInstalling`, `MinecraftAuthenticating`, `JavaRuntimeResolving`, `InstanceRepository`).
- **Docstrings (`///`):** Every `public` type, protocol, and method in `BlocksmithCore` gets a concise `///` doc comment explaining its contract and invariants. Inline comments explain **why**, not **what**.
- **Code Cleanliness:** Avoid duplicating logic across modules or tests; extract focused helpers and keep functions shallow with early returns.
