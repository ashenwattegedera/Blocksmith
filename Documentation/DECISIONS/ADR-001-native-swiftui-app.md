# ADR-001: Native SwiftUI Application (macOS 14+ & Apple Silicon First)

- **Status:** Accepted
- **Date:** 2026-11-30

## Context

Most cross-platform Minecraft launchers rely on Qt, Electron, or JVM-hosted UI toolkits. While functional, they often feel foreign on macOS, consume excessive memory, lack native integration with macOS Keychain, system settings, and native controls, and ship heavyweight runtimes. Blocksmith aims to deliver Prism Launcher-grade capability in a polished macOS-native experience tailored first to Apple Silicon Macs.

## Decision

Build Blocksmith as a native **Swift 6** and **SwiftUI** macOS application targeting **macOS 14.0 (Sonoma)** minimum, **Apple Silicon (`arm64`) first**, using Apple system frameworks (`Foundation`, `SwiftUI`, `Observation`, `CryptoKit`, `Security`, `OSLog`) with zero third-party dependencies in v1.

Because discovering system JDKs via `/usr/libexec/java_home` and spawning arbitrary user-installed `java` processes is incompatible with the macOS App Sandbox, Blocksmith will be distributed directly (signed with Developer ID and notarized in M11) with **App Sandbox disabled** rather than via the Mac App Store.

## Consequences

- **Positive:** Native macOS look and feel (`NavigationSplitView`, `Settings` scene, SF Symbols, menu bar commands, native performance), low memory footprint, zero external dependency risk, and direct access to Apple Silicon `arm64` optimizations.
- **Negative / Trade-offs:** macOS-only UI (no cross-platform Windows/Linux UI sharing), requires macOS 14+, and cannot distribute via the Mac App Store while executing arbitrary system Java binaries.

## Alternatives Considered

1. **Electron / Tauri web wrapper:** Rejected because it feels like a packaged web app rather than a native Mac utility and adds Chromium/runtime overhead.
2. **Swift + AppKit only:** Rejected because SwiftUI on macOS 14+ provides clean declarative scenes, `NavigationSplitView`, `Settings`, and `@Observable` ergonomics while still permitting AppKit bridging only if a specific edge case requires it.
3. **Mac App Store distribution with App Sandbox:** Rejected because App Sandbox blocks spawning arbitrary external JDK executables outside the container.
