# ADR-010: MVVM Presentation with Swift `Observation`

- **Status:** Accepted
- **Date:** 2026-11-30

## Context

Blocksmith's UI includes reactive screens (Library grid/list, Instance Editor, live Downloads progress, live Console logs, Accounts, Settings) that must stay responsive while asynchronous operations run in `BlocksmithCore`. We must choose a state management pattern compatible with macOS 14+, Swift 6 strict concurrency, and testability.

## Decision

Adopt an **MVVM presentation architecture** powered by Swift's built-in **`Observation` (`@Observable`)** framework and **`@MainActor`** isolation:

- Views remain declarative and free of business logic or direct `FileManager`/`URLSession`/`Process` calls.
- `@MainActor @Observable final class <Feature>ViewModel` classes own UI state and invoke `BlocksmithApplication` coordinators injected from `AppDependencies`.
- Zero third-party state management frameworks (no TCA, RxSwift, etc.).

## Consequences

- **Positive:** Fine-grained SwiftUI view invalidation on macOS 14+, clean Swift 6 `@MainActor` sendability guarantees, straightforward ViewModel unit testing with mock coordinators, and zero external dependencies.
- **Negative / Trade-offs:** Requires discipline to keep ViewModels focused on presentation state rather than letting domain orchestration creep back into `BlocksmithApp`.

## Alternatives Considered

1. **The Composable Architecture (TCA) or Redux-style store:** Rejected to avoid third-party framework lock-in and unnecessary boilerplate.
2. **`ObservableObject` + `@Published` (Combine):** Rejected because `@Observable` is native to macOS 14+, cleaner in Swift 6, and avoids Combine imports.
