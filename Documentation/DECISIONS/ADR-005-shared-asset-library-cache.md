# ADR-005: Shared Minecraft Asset, Library & Version Cache

- **Status:** Accepted
- **Date:** 2026-11-30

## Context

Minecraft releases require hundreds of megabytes of assets (`assets/objects/`), Java libraries (`libraries/`), and client JARs (`versions/`). Copying these immutable files into every instance directory would waste gigabytes of SSD space and force redundant downloads whenever a user creates a second instance on the same Minecraft version.

## Decision

Separate immutable shared Minecraft artifacts from instance-specific gameplay data under `~/Library/Application Support/Blocksmith/`:

- **Shared:** `assets/indexes/`, `assets/objects/`, `libraries/`, `versions/`, `cache/`, `logs/`
- **Per-Instance (`instances/<id>/`):** `instance.json`, `metadata/`, `logs/`, and `minecraft/` (`mods/`, `config/`, `saves/`, `resourcepacks/`, `shaderpacks/`)

This follows the proven separation model used by Prism Launcher.

## Consequences

- **Positive:** Two Fabric or Vanilla instances on `1.21.4` share 100% of common assets and libraries, speeding up instance creation and saving disk space while keeping worlds, mods, and configs completely isolated.
- **Negative / Trade-offs:** Concurrent installations must coordinate writes to shared cache paths through an actor (`DownloadEngine`) and never delete shared artifacts without reference checks; legacy native `.dylib` extraction uses per-instance `metadata/natives/` to avoid cross-version native conflicts.

## Alternatives Considered

1. **Full per-instance copies of `assets/` and `libraries/`:** Rejected due to massive disk duplication and slow instance creation/cloning.
