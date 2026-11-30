# ADR-007: Protocol-Based Mod Loader Adapters

- **Status:** Accepted
- **Date:** 2026-11-30

## Context

Minecraft supports multiple mod loaders—Fabric, Forge, NeoForge, and Quilt—plus unmodded Vanilla. Each loader differs significantly in metadata APIs, inheritance structure, and installer execution (Fabric exposes launcher-ready JSON profiles via Fabric Meta, whereas Forge/NeoForge use installer JAR processors and distinct version formats).

## Decision

Model mod loaders as pluggable adapters conforming to `ModLoaderInstalling` and resolved via `ModLoaderRegistry`:

- `VanillaInstaller` (baseline Mojang profile)
- `FabricInstaller` (**first implementation**, leveraging Fabric Meta v2 launcher-ready profiles)
- `QuiltInstaller` (separate adapter)
- `ForgeInstaller` and `NeoForgeInstaller` (**separate adapters**, never merged into one brittle implementation)

## Consequences

- **Positive:** Installation and launch pipelines interact with a clean uniform interface while allowing each loader adapter to handle its own metadata and installation mechanics independently.
- **Negative / Trade-offs:** Requires maintaining separate adapter tests and fixtures per loader, especially for Forge/NeoForge installer steps.

## Alternatives Considered

1. **Single generic loader installer with conditional `if/switch` branches everywhere:** Rejected because Forge/NeoForge and Fabric install models diverge significantly.
2. **Hardcoding Fabric directly inside `MinecraftVersionResolver`:** Rejected to keep Vanilla resolution cleanly decoupled from loader ecosystems.
