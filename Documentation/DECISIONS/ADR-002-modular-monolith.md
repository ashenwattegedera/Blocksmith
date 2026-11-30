# ADR-002: Modular Monolith Architecture

- **Status:** Accepted
- **Date:** 2026-11-30

## Context

Blocksmith coordinates diverse concerns: instance persistence, Mojang metadata resolution, concurrent downloads, Java runtime detection, child process management, authentication, mod loaders, and modpack importing. We need clear internal separation of responsibilities without introducing multi-process IPC complexity.

## Decision

Structure Blocksmith as a **modular monolith** running inside one native macOS application process, organized into explicit layers (Presentation -> Application -> Domain <- Infrastructure) and logical modules (`Instances`, `Minecraft`, `Downloads`, `Runtime`, `Launch`, `Loaders`, `Authentication`, `Mods`, `Modpacks`, `Storage`).

## Consequences

- **Positive:** Fast in-process calls, straightforward debugging, single deployment artifact, strict compile-time interfaces between modules, and easy reuse of the core engine in a future CLI tool.
- **Negative / Trade-offs:** Discipline is required to keep module boundaries intact so features do not reach across layers directly.

## Alternatives Considered

1. **Microservices / XPC helper daemons for each subsystem:** Rejected as unnecessary complexity; XPC serialization and lifecycle management would slow development without solving an actual isolation problem (Minecraft itself already runs in its own child `Process`).
2. **Unstructured single-target app:** Rejected because coupling SwiftUI views directly to `URLSession`, `FileManager`, and `Process` quickly creates untestable code.
