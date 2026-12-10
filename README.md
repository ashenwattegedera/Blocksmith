<div align="center">

<img src="Documentation/Assets/app-icon.png" width="128" height="128" alt="Blocksmith App Icon" />

# Blocksmith

**A native macOS Minecraft launcher crafted with Swift 6 and SwiftUI.**

Apple Silicon first, built around macOS interface conventions, strict module boundaries, independent isolated instances, verified concurrent downloads, multi-loader & modpack support, and zero third-party runtime dependencies.

[![Swift 6](https://img.shields.io/badge/Swift-6.0%20Strict%20Concurrency-F05138?style=flat-square&logo=swift&logoColor=white)](https://swift.org)
[![Platform](https://img.shields.io/badge/macOS-14.0%2B%20Sonoma-007AFF?style=flat-square&logo=apple&logoColor=white)](https://developer.apple.com/macos/)
[![Architecture](https://img.shields.io/badge/Apple%20Silicon-arm64%20first-34C759?style=flat-square)](#architecture)
[![Dependencies](https://img.shields.io/badge/Dependencies-Apple%20Frameworks%20Only-5856D6?style=flat-square)](#technology-stack)
[![Milestones](https://img.shields.io/badge/Progress-M1%E2%80%93M11%20Complete-0A84FF?style=flat-square)](#milestone-progress)
[![License: MIT](https://img.shields.io/badge/License-MIT-green?style=flat-square)](LICENSE)

</div>

---

## Project Status

- **Current Phase:** **M1–M11 Complete** — Full launcher, authentication, mod loaders, mod/modpack management, and macOS release packaging
- **Current Version:** `v1.0.0` ([CHANGELOG.md](CHANGELOG.md))
- **Verified Baseline:** **153 `BlocksmithCore` tests** (domain, infrastructure, application, integration) + **38 `BlocksmithAppTests`** passing with Swift 6 strict concurrency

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
        Views["Views & ViewModels (No FileManager / Infrastructure imports)"]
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
- **`BlocksmithApp`** imports `BlocksmithInfrastructure` **only** inside `AppDependencies.swift` and contains zero direct `FileManager` calls (minimal `AppKit` usage is limited to macOS clipboard and system colors in `AccountsView`).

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
Installing versions, loaders (Fabric, Quilt, Forge, NeoForge), and Modrinth content needs no credentials. **Launching Minecraft requires a signed-in Microsoft account** — Blocksmith `v1.0.0` ships with its Mojang-approved public `BlocksmithMicrosoftClientID` and `blocksmith://auth/callback` URL scheme preconfigured in `BlocksmithApp/Info.plist`. CurseForge browsing is optional and requires an API key.

| Feature | Required for | Environment Variable | `Info.plist` / Build Setting |
| --- | --- | --- | --- |
| Microsoft OAuth Client ID (preconfigured) | Sign-in and launching | `BLOCKSMITH_MICROSOFT_CLIENT_ID` | `BlocksmithMicrosoftClientID` (`BLOCKSMITH_MICROSOFT_CLIENT_ID`) |
| Microsoft OAuth Redirect URI (`blocksmith://auth/callback`) | Sign-in | `BLOCKSMITH_MICROSOFT_REDIRECT_URI` | `BlocksmithMicrosoftRedirectURI` |
| CurseForge Core v1 API Key | CurseForge mods and modpacks | `BLOCKSMITH_CURSEFORGE_API_KEY` | `BlocksmithCurseForgeAPIKey` (`BLOCKSMITH_CURSEFORGE_API_KEY`) |

- **Override or custom builds:** Passing environment variables at terminal/Xcode launch overrides `Info.plist`, or pass `BLOCKSMITH_MICROSOFT_CLIENT_ID=...` / `BLOCKSMITH_CURSEFORGE_API_KEY=...` when packaging with `scripts/package_release.sh`.

### Build, Test & Package

```bash
# Run all BlocksmithCore unit & offline integration suites
swift test --package-path BlocksmithCore

# Build and run the macOS app & UI ViewModel tests
xcodebuild clean test -project Blocksmith.xcodeproj -scheme Blocksmith -destination 'platform=macOS,arch=arm64'

# Package Blocksmith.app, .dmg, .zip, and SHA256SUMS.txt into build/release/
./scripts/package_release.sh --version 1.0.0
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
| **M11 — Release Engineering** | Preconfigured OAuth plist, entitlements, `.dmg`/`.zip` packaging script, release CI & docs | Done |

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
├── Documentation/                      # Architecture specs, ADRs, release & troubleshooting guides
├── scripts/                            # Release packaging, signing, and notarization scripts
├── CHANGELOG.md                        # Versioned release notes
└── .github/workflows/                  # Apple Silicon CI & macOS Release workflows
```

---

## Documentation Map

| Document | Purpose |
| --- | --- |
| [Architecture Specification](Documentation/ARCHITECTURE.md) | Layered modular monolith, module contracts, pipelines, Swift 6 concurrency |
| [Data Format & Storage](Documentation/DATA_FORMAT.md) | `Application Support` directory layout, JSON schemas, Keychain contract, staging |
| [Implementation Roadmap](Documentation/ROADMAP.md) | Milestones M1–M11, MVP acceptance criteria, risk register, Git workflow |
| [Release Engineering](Documentation/RELEASE_ENGINEERING.md) | Signing, `notarytool` notarization, `Info.plist`/entitlements, `.dmg`/`.zip` packaging |
| [Troubleshooting Guide](Documentation/TROUBLESHOOTING.md) | Gatekeeper bypass for unsigned builds, Java/Rosetta 2, sign-in, logs & paths |
| [Portable Mode Plan](Documentation/PORTABLE_MODE.md) | Post-M11 feasibility study and phased plan for self-contained portable data roots |
| [Testing Strategy](Documentation/TESTING_STRATEGY.md) | Unit, integration, Zip-slip/process security tests, mocking & CI blueprint |
| [Coding Conventions](Documentation/CODING_CONVENTIONS.md) | Swift 6 concurrency rules, import boundaries, MVVM patterns, logging security |
| [Architecture Decision Records](Documentation/DECISIONS/README.md) | Index of ADR-001 through ADR-011 |
| [Changelog](CHANGELOG.md) | Release history and feature summary for `v1.0.0` |

---

## Git & Commit Workflow

- **Branches:** `main` (milestone-tagged releases) ← `develop` (integration) ← `feature/<scope>` / `fix/<scope>`
- **Commits:** [Conventional Commits](https://www.conventionalcommits.org/) — e.g. `feat(modpacks): implement ModpackCoordinator for import, export, and update diffing`, `docs(readme): beautify README with rendered app icon and updated M10 status`.
- See [Implementation Roadmap](Documentation/ROADMAP.md) for milestone verification gates.

---

## License

Blocksmith is open-source software licensed under the [MIT License](LICENSE).
