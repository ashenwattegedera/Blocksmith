<div align="center">

<img src="Documentation/Assets/app-icon.png" width="128" height="128" alt="Blocksmith App Icon" />

# Blocksmith

**A native macOS Minecraft launcher crafted with Swift 6 and SwiftUI.**

Apple Silicon first, built around macOS interface conventions, strict module boundaries, independent isolated instances, verified concurrent downloads, multi-loader & modpack support, and zero third-party runtime dependencies.

[![Swift 6](https://img.shields.io/badge/Swift-6.0%20Strict%20Concurrency-F05138?style=flat-square&logo=swift&logoColor=white)](https://swift.org)
[![Platform](https://img.shields.io/badge/macOS-14.0%2B%20Sonoma-007AFF?style=flat-square&logo=apple&logoColor=white)](https://developer.apple.com/macos/)
[![Architecture](https://img.shields.io/badge/Apple%20Silicon-arm64%20first-34C759?style=flat-square)](#architecture)
[![Dependencies](https://img.shields.io/badge/Dependencies-Apple%20Frameworks%20Only-5856D6?style=flat-square)](#technology-stack)
[![Milestones](https://img.shields.io/badge/Progress-M1%E2%80%93M10%20Complete-0A84FF?style=flat-square)](#milestone-progress)

</div>

---

## Project Status

- **Current Phase:** Core launcher, authentication, mod loaders, mod management, and modpack ecosystem implemented (**M1–M10 Complete**)
- **Next Milestone:** `M11 — Release Engineering` (Developer ID signing, `notarytool` notarization, `.dmg` packaging, release workflow)
- **Verified Baseline:** **148 `BlocksmithCore` tests** (domain, infrastructure, application, integration) + **29 `BlocksmithAppTests`** passing with Swift 6 strict concurrency

---

## Core Features

| Area | Highlights |
| --- | --- |
| **Library & Instances** | Independent instance isolation (`mods/`, `saves/`, `config/`, `resourcepacks/`, `shaderpacks/`) sharing global `assets/`, `libraries/`, and `versions/`; grid & list views, sorting, search, cloning, running-guard delete, `.blocksmith.zip` export/import |
| **Modpack Ecosystem** | Search & install **Modrinth** packs (`.mrpack`), browse **CurseForge** packs (`classId=4471`), drag-and-drop **`.mrpack`**, **CurseForge `.zip`**, **Prism/MultiMC `.zip`**, or **`.blocksmith.zip`** into Library, incremental update diffing preserving `saves/`, `.mrpack` export, Zip-slip & symlink guards |
| **Mods & Content** | Search & install from **Modrinth v2** (first-class) and **CurseForge Core v1**, automatic required dependency graph resolution with cycle detection, SHA-1 + SHA-512 verification, enable/disable (`.jar` ↔ `.jar.disabled`, `.zip` ↔ `.zip.disabled`), update checks, per-instance Content tab |
| **Mod Loaders** | Protocol-based `ModLoaderInstalling` adapters for **Vanilla**, **Fabric** (priority), **Quilt**, **Forge**, and **NeoForge**, integrated directly into installation inheritance merging and instance configuration |
| **Installation Engine** | Bounded concurrent `URLSession` `DownloadEngine` with exponential backoff retry, `CryptoKit` SHA-1 / SHA-512 verification, cache short-circuiting, atomic `.part` staging (`staging/<op-id>/`), and crash recovery |
| **Java & Live Console** | `/usr/libexec/java_home -V` discovery, `arm64`/`x86_64` inspection, Mojang `javaVersion.majorVersion` matching, rule-evaluated JVM/game arguments, `Foundation.Process` execution, live `stdout`/`stderr` log search/export, rotating logs, `crash-reports/` access |
| **Microsoft Auth** | `ASWebAuthenticationSession` OAuth 2.0 + PKCE -> Xbox Live -> XSTS -> Minecraft Services token chain, macOS Keychain storage (`com.blocksmith.launcher.auth`), multi-account switching, automatic token refresh, launch token injection |
| **Settings** | Native macOS Settings scenes (`⌘,`): global defaults (JVM RAM presets, Java selection, download concurrency, storage paths, launcher preferences) |

---

## Architecture

Blocksmith follows a strict **layered modular monolith** separating pure domain logic and application orchestration (`BlocksmithCore` Swift Package) from the SwiftUI macOS shell (`BlocksmithApp`).

```mermaid
flowchart TB
    subgraph App["BlocksmithApp (macOS 14+ / SwiftUI + @Observable)"]
        Views["Views & ViewModels (No FileManager / AppKit / Infrastructure imports)"]
        DI["AppDependencies (Composition Root — imports BlocksmithInfrastructure)"]
    end

    subgraph Core["BlocksmithCore (Local Swift 6 Package)"]
        Application["BlocksmithApplication\nCoordinators & Use Cases (Foundation + Domain only)"]
        Domain["BlocksmithDomain\nModels, Validators, Protocols, Errors (Foundation only)"]
        Infrastructure["BlocksmithInfrastructure\nURLSession, CryptoKit, Keychain, OSLog, java_home, Process, JSON/ZIP"]
    end

    Views --> Application
    DI --> Application
    DI --> Infrastructure
    Application --> Domain
    Infrastructure --> Domain
```

**Architectural Invariants:**
- **`BlocksmithDomain`** imports `Foundation` only — zero UI, networking, Keychain, or process dependencies.
- **`BlocksmithApplication`** imports `Foundation` and `BlocksmithDomain` only.
- **`BlocksmithInfrastructure`** implements domain protocols (`HTTPClient`, `Downloading`, `InstanceRepository`, `ModProviding`, `ModpackProvider`, `ModpackArchiveHandling`, `ModLoaderInstalling`, `MinecraftAuthenticating`, `JavaProcessManaging`) and never leaks concrete types upward.
- **`BlocksmithApp`** imports `BlocksmithInfrastructure` **only** inside `AppDependencies.swift` and contains zero `AppKit` or direct `FileManager` calls.

---

## Technology Stack

| Component | Choice |
| --- | --- |
| **Language** | Swift 6 (`strict concurrency` enabled everywhere) |
| **UI Framework** | SwiftUI + Observation (`@Observable`, `@MainActor`) |
| **Minimum OS** | macOS 14.0 Sonoma (`arm64` Apple Silicon first) |
| **Security & Hashing** | macOS Keychain Services (`Security`), `CryptoKit` (SHA-1 & SHA-512), `ArchivePathValidator` Zip-slip/symlink inspection and metadata path validation, Forge/NeoForge installer & processor checksum verification, `.mrpack` download host allowlist |
| **Subprocess & Runtimes** | `Foundation.Process` with explicit argument arrays (`/usr/libexec/java_home`, `java`, `/usr/bin/zip`, `/usr/bin/unzip`) |
| **External Dependencies** | **None** in v1 — Apple system frameworks only |

---

## Quick Start

### Prerequisites
- **macOS:** 14.0 Sonoma or newer (Apple Silicon recommended)
- **Toolchain:** Xcode 16+ / Swift 6 toolchain (verified on Swift 6 / Xcode 27.2)
- **System Java (for launching Minecraft):** One or more JDKs installed (Java 8, 17, or 21+ discoverable via `/usr/libexec/java_home -V`)

### Provider Credentials
Installing versions, loaders (Fabric, Quilt, Forge, NeoForge), and Modrinth content needs no credentials. **Launching Minecraft requires a signed-in Microsoft account**, and Microsoft sign-in requires an OAuth client ID that you supply. CurseForge browsing is optional and needs an API key.

| Feature | Required for | Environment Variable | `Info.plist` Key |
| --- | --- | --- | --- |
| Microsoft OAuth Client ID | Sign-in and launching | `BLOCKSMITH_MICROSOFT_CLIENT_ID` | `BlocksmithMicrosoftClientID` |
| Microsoft OAuth Redirect URI (optional, defaults to `blocksmith://auth/callback`) | Sign-in | `BLOCKSMITH_MICROSOFT_REDIRECT_URI` | `BlocksmithMicrosoftRedirectURI` |
| CurseForge Core v1 API Key | CurseForge mods and modpacks | `BLOCKSMITH_CURSEFORGE_API_KEY` | `BlocksmithCurseForgeAPIKey` |

- **Client ID:** register a public client ("Mobile and desktop applications") in Microsoft Entra ID with the redirect URI above. Minecraft Services may also require your application to be approved before it can request Minecraft tokens.
- **Environment variables** are read only when the app is started from Xcode (set them under *Product › Scheme › Edit Scheme › Run › Environment Variables*) or from a terminal. Apps opened from Finder do not inherit them, so release builds should use the `Info.plist` keys.
- Values are read at app start; restart Blocksmith after changing them.

### Build & Run Tests

```bash
# Run all BlocksmithCore unit & offline integration suites
swift test --package-path BlocksmithCore

# Build and run the macOS app & UI ViewModel tests
xcodebuild clean test -project Blocksmith.xcodeproj -scheme Blocksmith -destination 'platform=macOS,arch=arm64'
```

Or open `Blocksmith.xcodeproj` in Xcode, select the **Blocksmith** scheme (`My Mac`), and press **`⌘R`** to launch or **`⌘U`** to run tests.

---

## Milestone Progress

| Milestone | Scope | Status |
| --- | --- | --- |
| **M1 — Foundation** | Xcode app target, `BlocksmithCore` SPM package, `MinecraftInstance` JSON store, CI | Done |
| **M2 — Native Interface** | `DesignSystem`, Library grid/list, Instance Editor, Downloads, Console, Settings | Done |
| **M3 — Minecraft Metadata** | `MojangAPIClient`, version inheritance merger, macOS `arm64` rule evaluator | Done |
| **M4 — Installation Engine** | Concurrent `DownloadEngine`, SHA-1 checks, 7-stage pipeline, crash recovery | Done |
| **M5 — Java & Launching** | `/usr/libexec/java_home` resolver, launch args builder, live process console & crash reports | Done |
| **M6 — Instance Management** | Create wizard, clone, running-safe delete, `.blocksmith.zip` export/import | Done |
| **M7 — Authentication** | Microsoft OAuth + PKCE -> Xbox Live -> XSTS -> MC Services, Keychain multi-account | Done |
| **M8 — Mod Loaders** | `ModLoaderRegistry` + Vanilla, Fabric, Quilt, Forge, and NeoForge adapters | Done |
| **M9 — Mod Management** | Modrinth & CurseForge mod/pack search, SHA-512 checks, dependency resolver, `.disabled` toggles | Done |
| **M10 — Modpack Ecosystem** | `.mrpack` / CurseForge / Prism / MultiMC import, drag-and-drop, update diffing, `.mrpack` export | Done |
| **M11 — Release Engineering** | Developer ID signing, notarization, `.dmg` packaging, release workflow | Queued |

---

## Repository Structure

```text
Blocksmith/
├── Blocksmith.xcodeproj/               # macOS Xcode project & BlocksmithAppTests target
├── BlocksmithApp/                      # SwiftUI macOS application & composition root
│   ├── AppIcon.icon/                   # Dynamic macOS Icon Composer bundle
│   ├── BlocksmithApp.swift             # WindowGroup & Settings scenes
│   ├── AppState.swift                  # Sidebar & navigation state
│   ├── AppDependencies.swift           # Composition root (sole Infrastructure bridge)
│   ├── RootView.swift                  # NavigationSplitView shell
│   ├── DesignSystem/                   # Tokens, badges, cards, headers
│   └── Features/                       # Library (+ ModpackBrowserSheet), InstanceEditor,
│                                       # Downloads, Console, Accounts, Mods, Settings
├── BlocksmithAppTests/                 # ViewModel & app state test suite
├── BlocksmithCore/                     # UI-independent Swift 6 package
│   ├── Package.swift
│   ├── Sources/
│   │   ├── BlocksmithDomain/           # Instances, Minecraft, Downloads, Runtime, Launch,
│   │   │                               # Loaders, Authentication, Mods, Modpacks, Storage
│   │   ├── BlocksmithApplication/      # Coordinators & use cases
│   │   └── BlocksmithInfrastructure/   # Networking, crypto, JSON/ZIP storage, java_home, Process, Keychain
│   └── Tests/                          # Domain, Application, Infrastructure & Integration tests
├── Fixtures/                           # Recorded Mojang & Fabric JSON fixtures for offline tests
├── Documentation/                      # Architecture specs, ADRs, icon assets, roadmap
└── .github/workflows/ci.yml            # Apple Silicon CI verification workflow
```

---

## Documentation Map

| Document | Purpose |
| --- | --- |
| [Architecture Specification](Documentation/ARCHITECTURE.md) | Layered modular monolith, module contracts, pipelines, Swift 6 concurrency |
| [Data Format & Storage](Documentation/DATA_FORMAT.md) | `Application Support` directory layout, JSON schemas, Keychain contract, staging |
| [Implementation Roadmap](Documentation/ROADMAP.md) | Milestones M1–M11, MVP acceptance criteria, risk register, Git workflow |
| [Testing Strategy](Documentation/TESTING_STRATEGY.md) | Unit, integration, Zip-slip/process security tests, mocking & CI blueprint |
| [Coding Conventions](Documentation/CODING_CONVENTIONS.md) | Swift 6 concurrency rules, import boundaries, MVVM patterns, logging security |
| [Architecture Decision Records](Documentation/DECISIONS/README.md) | Index of ADR-001 through ADR-011 |

---

## Git & Commit Workflow

- **Branches:** `main` (milestone-gated releases) ← `feature/<scope>` / `fix/<scope>`
- **Commits:** [Conventional Commits](https://www.conventionalcommits.org/) — e.g. `feat(modpacks): implement ModpackCoordinator for import, export, and update diffing`, `docs(readme): beautify README with rendered app icon and updated M10 status`.
- See [Implementation Roadmap](Documentation/ROADMAP.md) for milestone verification gates.
