# Blocksmith Testing & Quality Strategy

**Version:** 1.0  
**Date:** 2026-11-30

---

## 1. Testing Philosophy

A Minecraft launcher succeeds or fails on the reliability of its metadata resolution, download integrity, Java compatibility matching, and process lifecycle management. Blocksmith tests `BlocksmithCore` **independently of SwiftUI and without live network dependencies** by default.

### Core Principles

1. **Deterministic & Offline by Default:** Unit, integration, filesystem, and download tests run against local JSON fixtures and mocked HTTP transports—never requiring Mojang or Modrinth servers to be reachable.
2. **Real Concurrency & Real Filesystems Where Needed:** Filesystem repositories, atomic writes, staging cleanup, and process pipes are exercised against real temporary directories (`FileManager.default.temporaryDirectory`) and real child processes (`/usr/bin/env`, `/bin/echo`, or small test scripts), not trivial stubs.
3. **Zero Relaxed Assertions:** Every test run reported as passing must execute cleanly under Swift 6 strict concurrency without skipped tests or disabled assertions.

---

## 2. Test Pyramid & Categories

| Category | Target | What It Verifies | Network / External Deps |
| --- | --- | --- | --- |
| **Unit Tests** | `BlocksmithDomainTests`, `BlocksmithApplicationTests` | Version parsing, `inheritsFrom` merging, OS/arch rule evaluation, launch argument construction, Java compatibility rules, ViewModel/Coordinator logic | None (in-memory mocks) |
| **Integration Tests** | `BlocksmithIntegrationTests` | End-to-end Mojang/Fabric metadata retrieval -> dependency resolution -> staged install using mock HTTP + temp storage | Mock `HTTPClient` + `Fixtures/` |
| **Filesystem Tests** | `BlocksmithInfrastructureTests` | `instance.json` read/write, schema version guards, atomic replacement, instance creation/cloning/deletion, staging cleanup | Isolated temp directory per test |
| **Download Tests** | `BlocksmithInfrastructureTests` | Bounded concurrency, retry with exponential backoff, SHA-1 verification, cancellation cleanup, cache hits | Local `URLProtocol` mock / loopback |
| **Runtime Tests** | `BlocksmithInfrastructureTests` | `/usr/libexec/java_home -V` parsing, `java -version` parsing, architecture detection, missing/incompatible runtime rejection | Recorded CLI outputs + local process |
| **Process Tests** | `BlocksmithInfrastructureTests` | Argument array execution, `stdout`/`stderr` streaming, non-zero exit capture, crash report detection | Lightweight macOS test binaries |
| **UI Tests** | `BlocksmithUITests` | `NavigationSplitView` navigation, Library grid/list, New Instance & Editor sheets, Settings scenes | Mocked `AppDependencies` |
| **Manual E2E Tests** | Full app | Real Mojang download + real authenticated Minecraft launch on Apple Silicon | Live network + real account |

---

## 3. Mocking & Fixtures Architecture

### HTTP Mocking (`HTTPClient` / `MockURLProtocol`)

All infrastructure network clients (`MojangAPIClient`, `FabricAPIClient`, `DownloadEngine`, `ModrinthClient`, `AuthenticationClient`) depend on an injectable transport protocol or `URLSessionConfiguration` supporting `MockURLProtocol`. Tests register deterministic responses, HTTP status codes (`429`, `500`, `404`), simulated delays (for cancellation testing), and byte payloads in memory.

### `Fixtures/` Directory Layout

Recorded metadata lives in `Fixtures/` at the repository root and is bundled into test targets via SwiftPM `.copy("Fixtures")` or relative test fixture lookup:

```text
Fixtures/
├── Mojang/
│   ├── version_manifest_v2.json        # Trimmed official manifest (release + snapshot entries)
│   ├── 1.21.4.json                     # Modern version JSON (Java 21, arguments.jvm/game, osx-arm64)
│   └── 1.12.2.json                     # Legacy version JSON (Java 8, minecraftArguments string)
├── Fabric/
│   ├── loader-versions-1.21.4.json     # Fabric Meta loader list
│   └── fabric-1.21.4-profile.json      # Inherited profile testing inheritsFrom merging
├── Runtime/
│   ├── java_home_apple_silicon.txt     # Sample stderr from /usr/libexec/java_home -V
│   ├── java_home_empty.txt             # No Java runtime installed stderr
│   └── java_version_21_temurin.txt     # Sample java -version stderr
└── Instances/
    ├── valid_instance_v1.json          # Schema v1 instance.json
    └── future_instance_v99.json        # Unsupported future schema version
```

### Isolated Temporary Storage Pattern

Every filesystem test creates a unique directory under `FileManager.default.temporaryDirectory.appendingPathComponent("BlocksmithTests-\(UUID().uuidString)")` and removes it in `tearDown` / `defer` so parallel test execution never collides.

---

## 4. Edge-Case Verification Matrix

Every edge case identified in [Architecture Specification §9](ARCHITECTURE.md#9-edge-case-resilience-matrix) has dedicated automated tests:

| # | Scenario | Test Setup & Expected Result |
| --- | --- | --- |
| 1 | **Installation interrupted halfway** | Cancel `InstallationCoordinator` task after 2 of 5 downloads; verify shared verified artifacts remain in cache, `instance.json` is NOT committed, and next app startup cleans up `staging/<op-id>/`. |
| 2 | **SHA-1 checksum mismatch** | Serve corrupted bytes with a mismatched expected SHA-1; verify `DownloadEngine` deletes the `.part` file, retries once, throws `DownloadError.checksumMismatch`, and leaves `libraries/` untouched. |
| 3 | **Java executable disappears post-config** | Configure `instance.javaPath` pointing to a deleted/non-executable file; verify `LaunchInstanceUseCase` fails cleanly before spawning `Process` with `RuntimeError.executableNotFound`. |
| 4 | **Java major version incompatible** | Resolve a Java 21 Minecraft profile against a mock Java 8 runtime; verify `JavaRuntimeResolver` rejects it with `RuntimeError.incompatibleVersion(required: 21, found: 8)`. |
| 5 | **Two simultaneous installations** | Launch two concurrent installs referencing overlapping libraries; verify actor deduplication prevents file corruption and both instances finish with valid metadata. |
| 6 | **App closes / cancels mid-download** | Cancel active batch download; verify `AsyncThrowingStream` terminates cleanly, active `URLSession` tasks cancel, and no partial files remain in final cache paths. |
| 7 | **Minecraft process crashes** | Spawn a child process printing to `stderr`, writing a sample file into `minecraft/crash-reports/`, and exiting with code `1`; verify Console stream captures output and exit event surfaces the crash report URL. |
| 8 | **Delete instance while running** | Register an active process ID in `ProcessRegistry`, then call `InstanceCoordinator.deleteInstance(id:)`; verify deletion throws `InstanceError.instanceCurrentlyRunning` and leaves files intact. |
| 9 | **Invalid mod loader metadata** | Feed malformed JSON / missing `mainClass` / missing `inheritsFrom` target into `FabricInstaller`; verify installation aborts cleanly before modifying `instance.json`. |
| 10 | **Retry after a failed download** | Fail the first request for a destination (HTTP 404), then request it again or from a fallback mirror; verify `DownloadEngine` performs a fresh request instead of replaying the failure. |
| 11 | **Tampered Forge installer or processor output** | Serve an installer whose `.sha1` does not match (or is missing), and a processor output with a wrong or missing file; verify `LoaderError.integrityCheckFailed` and that the installer is never extracted. |
| 12 | **Malicious metadata paths** | Feed library/native `path` values with `..` or absolute prefixes, unsafe version IDs, and non-SHA-1 asset hashes; verify resolution fails with `MinecraftError.unsafeArtifactPath` or a decoding error. |
| 13 | **Untrusted `.mrpack` download hosts** | Import packs whose files use non-allowlisted hosts, `http://`, `file://`, or no hashes; verify the manifest is rejected and disallowed mirrors are dropped. |
| 14 | **Console switches to another instance** | Cancel the event consumer of a running process; verify its later output is still written to the log file and the instance is unregistered when it exits. |

---

## 5. CI/CD Verification Blueprint

GitHub Actions (`.github/workflows/ci.yml`) validates every pull request and push to `main` / `develop` on an **Apple Silicon macOS runner** (`macos-15` or newer `arm64` runner).

### Planned Pipeline Stages

1. **Format & Lint (when configured):** `swiftformat --lint` / `swiftlint --strict` (non-blocking or added cleanly once config files exist in M1/M2).
2. **Core Package Build & Tests:**
   ```bash
   swift build --package-path BlocksmithCore
   swift test --package-path BlocksmithCore
   ```
3. **macOS App Build & Test:**
   ```bash
   xcodebuild test \
     -project Blocksmith.xcodeproj \
     -scheme Blocksmith \
     -destination 'platform=macOS,arch=arm64'
   ```
4. **Release Packaging (M11 only):** Archive, Developer ID sign, `xcrun notarytool submit --wait`, staple, and attach `.dmg` / `.zip` to tagged releases.
