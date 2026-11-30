# Blocksmith

A native macOS Minecraft launcher built with **Swift 6** and **SwiftUI** — Apple Silicon first, designed around macOS interface conventions, with independent instances, mod loader support, system Java management, and a modular core engine.

> **Naming note:** The GitHub repository is named `BlackSmith` (`ashenwattegedera/BlackSmith`), while the application, Swift package, modules, and Application Support directory use **Blocksmith** (`BlocksmithApp`, `BlocksmithCore`, `~/Library/Application Support/Blocksmith/`).

---

## Project Status

- **Current Phase:** Pre-development / Architecture & Specification complete
- **Next Milestone:** `M1 — Foundation` ([Sprint 1 Implementation Prompt](Documentation/PROMPTS/M1_FOUNDATION.md))
- **Target MVP:** `M1–M6` (Independent instances, Mojang metadata, installation & verification, system Java discovery, live process console, and native SwiftUI library)

---

## Core Functional Areas

| Area | Scope |
| --- | --- |
| **Library** | Independent Minecraft instances, version tracking, profiles, search/filtering, grid and list layouts |
| **Installation** | Mojang version manifest resolution, inheritance merging, concurrent verified downloads, atomic staging |
| **Mod Management** | Fabric (first), Forge, NeoForge, and Quilt adapters; Modrinth & CurseForge mods, resource packs, and shader packs |
| **Accounts** | Microsoft OAuth + PKCE -> Xbox Live -> XSTS -> Minecraft Services, Keychain token storage, multi-account switching |
| **Console & Diagnostics** | Live `stdout`/`stderr` streaming, timestamped log search/export, crash report access |
| **Settings** | System Java discovery & overrides, RAM allocation, download concurrency, storage paths, launcher preferences |

---

## Technology Stack

| Decision | Choice |
| --- | --- |
| Language | Swift 6 (strict concurrency) |
| UI Framework | SwiftUI + Observation (`@Observable`) |
| Minimum OS | macOS 14.0 Sonoma |
| Primary Architecture | Apple Silicon (`arm64`) first |
| Architecture Pattern | Modular monolith (`BlocksmithApp` + `BlocksmithCore`) |
| Distribution | Direct macOS distribution (Developer ID + Notarization; non-sandboxed for system Java execution) |
| Persistence | Schema-versioned JSON (`config/`, `instances/`), macOS Keychain for credentials |
| Networking & Integrity | `URLSession` + `CryptoKit` (SHA-1 verification) |
| Process Execution | `Foundation.Process` with explicit argument arrays |
| Dependencies | Apple frameworks only in v1 (zero third-party dependencies) |

---

## Documentation Map

| Document | Purpose |
| --- | --- |
| [Architecture Specification](Documentation/ARCHITECTURE.md) | Layered modular monolith, module contracts, installation & launch pipelines, Swift 6 concurrency, edge cases |
| [Data Format & Storage](Documentation/DATA_FORMAT.md) | `Application Support` layout, `instance.json` / `settings.json` / `accounts.json` schemas, Keychain contract, Mojang metadata & staging |
| [Implementation Roadmap](Documentation/ROADMAP.md) | Milestones M1–M11, MVP acceptance criteria, Sprint 1 breakdown, risk register, Git workflow |
| [Testing Strategy](Documentation/TESTING_STRATEGY.md) | Unit/integration/filesystem/process tests, HTTP mocking & fixtures, edge-case matrix, GitHub Actions CI blueprint |
| [Coding Conventions](Documentation/CODING_CONVENTIONS.md) | Swift 6 concurrency rules, import boundaries, SwiftUI/MVVM patterns, security & logging standards |
| [Architecture Decision Records](Documentation/DECISIONS/README.md) | Index of ADR-001 through ADR-011 |
| [M1 Implementation Prompt](Documentation/PROMPTS/M1_FOUNDATION.md) | Scoped AI-agent prompt and acceptance checklist for Sprint 1 (`M1 — Foundation`) |

---

## Planned Repository Structure

```text
BlackSmith/
├── BlocksmithApp/                  # Xcode macOS application target (SwiftUI + DI root)
│   ├── BlocksmithApp.swift
│   ├── AppState.swift
│   ├── AppDependencies.swift
│   ├── Resources/
│   ├── Features/                   # Library, InstanceEditor, Downloads, Console, Accounts, Settings
│   ├── DesignSystem/
│   └── Assets.xcassets/
├── BlocksmithCore/                 # Local Swift 6 package (UI-independent, CLI-reusable)
│   ├── Package.swift
│   ├── Sources/
│   │   ├── BlocksmithDomain/       # Models, rules, errors, protocols (Foundation only)
│   │   ├── BlocksmithApplication/  # Coordinators & use cases
│   │   └── BlocksmithInfrastructure/# URLSession, JSON storage, java_home, Process, Keychain, OSLog
│   └── Tests/
│       ├── BlocksmithDomainTests/
│       ├── BlocksmithApplicationTests/
│       ├── BlocksmithInfrastructureTests/
│       └── BlocksmithIntegrationTests/
├── Fixtures/                       # Recorded Mojang/Fabric JSON fixtures for deterministic tests
├── Documentation/                  # Technical specifications, ADRs, and sprint prompts
├── .github/workflows/
│   └── ci.yml
├── .gitignore
└── README.md
```

---

## Development Prerequisites

- **macOS:** 14.0 Sonoma or newer (Apple Silicon recommended)
- **Xcode:** Xcode 16+ / Swift 6 toolchain (verified environment: Swift 6.4.2, Xcode 27.2)
- **System Java (for runtime / launch testing in M5+):** Installed JDK(s) discoverable via `/usr/libexec/java_home -V` (Java 8, 17, or 21 depending on target Minecraft version)

---

## Git & Commit Workflow

- **Branches:** `main` (protected releases) ← `develop` (integration) ← `feature/<scope>` / `fix/<scope>`
- **Commits:** [Conventional Commits](https://www.conventionalcommits.org/) — e.g. `feat(library): add instance grid`, `feat(minecraft): implement version manifest client`, `fix(launch): resolve native library paths`, `docs(architecture): document module boundaries`.

See [Implementation Roadmap](Documentation/ROADMAP.md) for full milestone gates and branch rules.
