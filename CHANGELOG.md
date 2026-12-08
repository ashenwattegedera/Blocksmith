# Changelog

All notable changes to **Blocksmith** are documented in this file.

## [1.0.0] - 2026-12-08

Initial feature-complete release (**M1–M11**) for macOS 14.0+ (`arm64` Apple Silicon first).

### Added
- **App Foundation & Persistence (M1–M2):** Native Swift 6 / SwiftUI macOS launcher shell (`NavigationSplitView`) backed by the modular `BlocksmithCore` package (`BlocksmithDomain`, `BlocksmithApplication`, `BlocksmithInfrastructure`), schema-versioned atomic JSON persistence, Design System components, and Preferences (`⌘,`).
- **Minecraft Metadata & Verified Installation Engine (M3–M4):** Mojang `version_manifest_v2.json` discovery, `inheritsFrom` merging, macOS rule evaluation, bounded concurrent `URLSession` `DownloadEngine` with exponential backoff retry, `CryptoKit` SHA-1/SHA-512 verification, `.part` atomic commits under `staging/`, startup orphan cleanup, and live Downloads queue controls.
- **Java Runtimes & Live Process Console (M5):** `/usr/libexec/java_home -V` and Mach-O (`arm64` / `x86_64`) inspection, Java major-version matching, `Foundation.Process` launch execution with rotating logs, live stdout/stderr streaming, crash-report detection, and Finder reveal via `MacOSFileSystemOpener`.
- **Instance Lifecycle (M6):** Create wizard, cloning without duplicating shared `assets/`/`libraries/`, running-guard deletion, `.blocksmith.zip` export/import, and per-instance `InstanceEditorView`.
- **Microsoft Authentication (M7):** `ASWebAuthenticationSession` OAuth 2.0 + PKCE → Xbox Live → XSTS → Minecraft Services entitlement & profile verification, macOS Keychain token storage (`com.blocksmith.launcher.auth`), multi-account switching, automatic token refresh, and authenticated launch enforcement.
- **Mod Loaders (M8):** Protocol-based `ModLoaderInstalling` adapters for Vanilla, Fabric, Quilt, Forge, and NeoForge integrated directly into installation inheritance and instance setup.
- **Mods, Resource Packs & Shader Packs (M9):** Modrinth v2 and CurseForge Core v1 browsing/installation, required dependency graph resolution with cycle detection, SHA-1/SHA-512 checks, `.jar`/`.zip` ↔ `.disabled` toggling, and update checks.
- **Modpack Ecosystem (M10):** Remote Modrinth & CurseForge modpack catalog browser with determinate circular progress rings and installed-instance badges, drag-and-drop import (`.mrpack`, CurseForge `.zip`, Prism/MultiMC `.zip`, `.blocksmith.zip`), Zip-slip & symlink guards, incremental update diffing preserving `saves/`, and `.mrpack` export.
- **Release Engineering (M11):** Preconfigured approved `BlocksmithMicrosoftClientID` (`blocksmith://auth/callback`) and Hardened Runtime entitlements (`BlocksmithApp/Info.plist`, `BlocksmithApp/Blocksmith.entitlements`), reproducible `.app`/`.dmg`/`.zip`/`SHA256SUMS.txt` packaging script (`scripts/package_release.sh`), GitHub Actions `.github/workflows/release.yml` supporting Developer ID signing + `notarytool` notarization, and release/troubleshooting guides.
