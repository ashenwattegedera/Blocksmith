# Architecture Decision Records (ADRs)

This directory captures the foundational architectural decisions for **Blocksmith**. Future contributors and AI coding agents should treat these records as the source of truth unless a decision is explicitly superseded by a new ADR.

| ADR | Title | Status | Date |
| --- | --- | --- | --- |
| [ADR-001](ADR-001-native-swiftui-app.md) | Native SwiftUI Application (macOS 14+ & Apple Silicon First) | Accepted | 2026-11-30 |
| [ADR-002](ADR-002-modular-monolith.md) | Modular Monolith Architecture | Accepted | 2026-11-30 |
| [ADR-003](ADR-003-blocksmith-core-package.md) | Separate `BlocksmithCore` Swift Package | Accepted | 2026-11-30 |
| [ADR-004](ADR-004-json-instance-persistence.md) | Schema-Versioned JSON Persistence | Accepted | 2026-11-30 |
| [ADR-005](ADR-005-shared-asset-library-cache.md) | Shared Minecraft Asset, Library & Version Cache | Accepted | 2026-11-30 |
| [ADR-006](ADR-006-system-java-runtime.md) | System Java Runtime Detection Only | Accepted | 2026-11-30 |
| [ADR-007](ADR-007-protocol-based-loader-adapters.md) | Protocol-Based Mod Loader Adapters | Accepted | 2026-11-30 |
| [ADR-008](ADR-008-urlsession-download-engine.md) | Native `URLSession` & `CryptoKit` Download Infrastructure | Accepted | 2026-11-30 |
| [ADR-009](ADR-009-keychain-authentication-storage.md) | Microsoft OAuth + PKCE with macOS Keychain Storage | Accepted | 2026-11-30 |
| [ADR-010](ADR-010-mvvm-observation-presentation.md) | MVVM Presentation with Swift `Observation` | Accepted | 2026-11-30 |
| [ADR-011](ADR-011-filesystem-modpack-instance-management.md) | Filesystem-Based Instance & Provider-Based Modpack Management | Accepted | 2026-11-30 |

---

## Standard ADR Template

```markdown
# ADR-XXX: Title

- **Status:** Proposed | Accepted | Superseded
- **Date:** YYYY-MM-DD

## Context
What problem or architectural trade-off are we addressing?

## Decision
What did we decide to do?

## Consequences
- Positive outcomes
- Negative trade-offs / constraints

## Alternatives Considered
What alternatives were evaluated and why were they rejected?
```
