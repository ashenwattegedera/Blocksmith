# ADR-006: System Java Runtime Detection Only

- **Status:** Accepted
- **Date:** 2026-11-30

## Context

Different Minecraft generations require different Java LTS versions (older releases require Java 8; `1.18–1.20.4` require Java 17; `1.20.5+` require Java 21). Bundling or automatically downloading multiple full JDK distributions inside the launcher increases app complexity, maintenance burden, and licensing surface.

## Decision

Detect and use **system-installed Java runtimes** rather than bundling or auto-downloading JDKs in v1:

- Discover registered macOS JDKs via `/usr/libexec/java_home -V` and allow manual per-instance or global `java` executable overrides.
- Inspect each candidate via `java -version` and binary architecture checks, prioritizing Apple Silicon (`arm64`) runtimes.
- Match compatibility using Mojang's version metadata (`javaVersion.majorVersion`) rather than blindly choosing the newest installed JDK.

## Consequences

- **Positive:** Lean launcher footprint, respects user-managed JDKs (Homebrew, Temurin, Zulu, Oracle), prevents `UnsupportedClassVersionError` mismatches across Minecraft versions, and keeps runtime resolution clean behind `JavaRuntimeResolving`.
- **Negative / Trade-offs:** Users must have a compatible JDK installed on their Mac (e.g., Homebrew / Adoptium Temurin). Blocksmith mitigates this by clearly reporting the required Java version and path instructions when none is detected.

## Alternatives Considered

1. **Auto-downloading Adoptium/Mojang JREs into Application Support:** Deferred — `JavaRuntimeResolving` protocol allows adding an optional managed runtime provider in a future milestone if needed without changing `LaunchInstanceUseCase`.
2. **Always launching with the newest installed `java`:** Rejected because Minecraft 1.16.5 / Forge 1.12.2 fail on Java 21.
