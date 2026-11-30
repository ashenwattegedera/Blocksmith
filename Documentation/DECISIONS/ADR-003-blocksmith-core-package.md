# ADR-003: Separate `BlocksmithCore` Swift Package

- **Status:** Accepted
- **Date:** 2026-11-30

## Context

Mixing domain logic, installation pipelines, and infrastructure adapters inside the Xcode `.xcodeproj` app target couples business logic to SwiftUI, slows automated testing, and prevents reusing the launcher engine from a command-line interface later. Conversely, splitting every single module folder into 12 separate SwiftPM targets on day one adds boilerplate without immediate benefit.

## Decision

Isolate all non-UI launcher logic inside a local Swift 6 package **`BlocksmithCore`** (`BlocksmithCore/Package.swift`), compiled with Swift 6 strict concurrency and organized in v1 into **three library targets**:

1. `BlocksmithDomain` (`Foundation` only) — models, rules, errors, protocols, organized by domain folder.
2. `BlocksmithApplication` (`BlocksmithDomain`) — use cases and coordinators.
3. `BlocksmithInfrastructure` (`BlocksmithDomain`, `CryptoKit`, `Security`, `OSLog`) — concrete storage, networking, runtime, launch, and auth adapters.

`BlocksmithApp` imports `BlocksmithCore` targets and acts solely as the SwiftUI presentation layer and `AppDependencies` composition root.

## Consequences

- **Positive:** SwiftPM physically prevents `BlocksmithDomain` and `BlocksmithApplication` from importing `SwiftUI` or skipping layers; `swift test --package-path BlocksmithCore` tests the entire core engine headless in seconds; a future `BlocksmithCLI` executable target can depend directly on `BlocksmithCore`.
- **Negative / Trade-offs:** Requires keeping `BlocksmithCore` cleanly coordinated with `Blocksmith.xcodeproj` (see [Architecture Specification](../ARCHITECTURE.md)).

## Alternatives Considered

1. **Twelve separate SwiftPM targets in v1:** Deferred — domain folders inside the 3 architectural targets give clean separation now and can be promoted into standalone targets if compile times or team size justify it.
2. **Putting all code directly in the Xcode app target:** Rejected because SwiftUI coupling and `xcodebuild` overhead hurt unit testing and CLI reuse.
