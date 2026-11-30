# ADR-008: Native `URLSession` & `CryptoKit` Download Infrastructure

- **Status:** Accepted
- **Date:** 2026-11-30

## Context

Installing a modern Minecraft instance or modpack can require thousands of individual asset and library downloads. We need bounded concurrency, retries with exponential backoff, progress reporting, cancellation, caching, and SHA-1 verification without introducing third-party networking dependencies.

## Decision

Build Blocksmith's download engine on Apple's **`URLSession`**, **Swift Concurrency (`TaskGroup`, actors)**, and **`CryptoKit`**, exposed through the `Downloading` domain protocol:

- Concurrency limit enforced inside an actor (`DownloadEngine`).
- Streams write to `.part` files in `staging/`, verify SHA-1 + expected size before atomic move, and short-circuit on verified cache hits.
- Exponential backoff retries on transient HTTP/network failures and immediate support for Swift `Task` cancellation.
- Zero third-party networking libraries (`Alamofire`, `AsyncHTTPClient`, etc.).

## Consequences

- **Positive:** Zero external dependency surface, tight integration with macOS networking/proxies/TLS, full Swift 6 `Sendable`/actor safety, and straightforward mocking via `HTTPClient` / `URLProtocol`.
- **Negative / Trade-offs:** We own implementing concurrency pooling, backoff, and progress aggregation cleanly in `BlocksmithInfrastructure`.

## Alternatives Considered

1. **Alamofire or SwiftNIO `AsyncHTTPClient`:** Rejected to honor the zero-third-party-dependencies rule and keep the binary lean and auditable.
