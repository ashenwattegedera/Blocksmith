# ADR-011: Filesystem-Based Instance & Provider-Based Modpack Management

- **Status:** Accepted
- **Date:** 2026-11-30

## Context

Users expect to browse, back up, edit, and share Minecraft instance folders (`saves/`, `mods/`, `config/`, `resourcepacks/`, `shaderpacks/`) directly in Finder, and import modpacks from diverse sources (Modrinth `.mrpack`, CurseForge, local ZIPs, and Prism/MultiMC exports).

## Decision

Store every instance's gameplay data in standard macOS directories (`instances/<id>/minecraft/`) rather than opaque bundles or databases, and model modpack sources behind a unified **`ModpackProvider`** protocol:

- Each provider (`Modrinth`, `CurseForge`, `LocalArchive`, `PrismMultiMC`) translates source metadata into a resolved plan (Minecraft version, mod loader, verified downloads, overrides) before creating the instance.
- Modrinth is prioritized first for individual mods and modpacks, followed by CurseForge, local ZIPs, and Prism/MultiMC imports.
- Archive extraction must enforce path-traversal validation (Zip-slip protection) and hash verification for remote mod downloads.

## Consequences

- **Positive:** Full Finder transparency for worlds/screenshots/configs, easy backup/cloning, and clean extensibility as new modpack formats or APIs evolve.
- **Negative / Trade-offs:** External user edits inside `minecraft/mods/` mean the launcher must tolerate files added/removed outside the UI (re-scanning directory state cleanly).

## Alternatives Considered

1. **Database-backed virtual filesystem for mods/configs:** Rejected because Minecraft itself expects standard directories on disk and users routinely inspect `saves/` and `shaderpacks/` in Finder.
