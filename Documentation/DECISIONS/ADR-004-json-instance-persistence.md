# ADR-004: Schema-Versioned JSON Persistence

- **Status:** Accepted
- **Date:** 2026-11-30

## Context

Blocksmith needs to persist per-instance configuration (`instance.json`), global launcher settings (`settings.json`), and non-secret account profile metadata (`accounts.json`). We need a persistence approach that is inspectable, easy to back up/export alongside instance folders, and simple to evolve.

## Decision

Use **schema-versioned JSON files** (`"schemaVersion": 1`, ISO 8601 dates, atomic writes via temp file + `replaceItemAt`) for instance configuration, global settings, and non-secret account metadata, paired with macOS Keychain for secrets and standard filesystem directories for game data. Defer SQLite until query or indexing scale demonstrates a real need.

Instance game directories are persisted relative to the instance root (`"relativeGameDirectory": "minecraft"`) to preserve portability across instance clones and storage moves (see [Data Format Specification](../DATA_FORMAT.md)).

## Consequences

- **Positive:** Human-readable and debuggable configs, zero external database dependencies, each instance folder is self-contained and portable, and `schemaVersion` enables safe forward-compatibility guards and migrations.
- **Negative / Trade-offs:** No relational query engine across thousands of mods/logs (acceptable for v1 instance counts; SQLite can be introduced later as an index/cache behind repository protocols without changing domain contracts).

## Alternatives Considered

1. **SQLite / SwiftData / Core Data:** Rejected for v1 because instances should remain self-contained portable directories on disk and schema migrations for SwiftData add unnecessary complexity early on.
2. **Unversioned `UserDefaults` / plist:** Rejected because `UserDefaults` is unsuitable for portable per-instance configs and lacks explicit schema versioning.
