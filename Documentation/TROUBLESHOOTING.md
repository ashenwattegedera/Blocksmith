# Blocksmith Troubleshooting Guide

---

## 1. Opening Unsigned / Ad-Hoc Local Builds (macOS Gatekeeper)

If you downloaded or shared an ad-hoc signed build of `Blocksmith.app` (without Apple Developer ID notarization), macOS Gatekeeper may display *"Blocksmith cannot be opened because the developer cannot be verified"* or *"Blocksmith is damaged"*.

1. **System Settings bypass:** Try opening `Blocksmith.app` once, open **System Settings › Privacy & Security**, scroll down, and click **Open Anyway**.
2. **Quarantine removal (for developer/testing builds):**
   ```bash
   xattr -dr com.apple.quarantine /Applications/Blocksmith.app
   ```

---

## 2. Java Runtime Issues

### "No Compatible Java Runtime Found"
Blocksmith discovers system JDKs via `/usr/libexec/java_home -V` and enforces Mojang's required `javaVersion.majorVersion`:
- **Minecraft 1.20.5+:** Java 21+
- **Minecraft 1.18 – 1.20.4:** Java 17+
- **Minecraft 1.16.5 and older:** Java 8

Install the required JDK (e.g., Eclipse Temurin `arm64` `.pkg` or Homebrew `--cask temurin@21`), then open **Blocksmith › Settings › Java** (or edit the instance's **Java** tab) and click **Detect System Java**.

### Pre-1.19 Minecraft & Native Libraries on Apple Silicon
Older Minecraft releases (`< 1.19`) do not ship native `osx-arm64` LWJGL binaries.
- Ensure **Rosetta 2** is installed (`softwareupdate --install-rosetta`).
- Install an **`x86_64`** JDK 8 / 17 alongside your ARM64 JDKs and select it in **Instance Editor › Java** so `LaunchArgumentBuilder` uses compatible macOS `x86_64` natives.

---

## 3. Microsoft Sign-In & Keychain

- **Sign-in window won't appear or reports OAuth not configured:** Release builds embed the approved `BlocksmithMicrosoftClientID` in `BlocksmithApp/Info.plist`. If launching directly from a custom Xcode build without `Info.plist` expansion, verify `BLOCKSMITH_MICROSOFT_CLIENT_ID` is set in your scheme or build settings.
- **Account entitlement error:** Signing in requires a Microsoft account that owns **Minecraft: Java Edition** (verified against Xbox Live, XSTS, and Minecraft Services entitlements).
- **Keychain prompts:** Refresh/access tokens are stored in your login macOS Keychain under `com.blocksmith.launcher.auth`. Never copy Keychain entries manually; use **Re-authenticate** in **Accounts** if tokens expire or move to another Mac.

---

## 4. CurseForge API Key Notice

Modrinth works out of the box with zero configuration. CurseForge browsing requires a CurseForge Core v1 API key:
- Launch from Terminal/Xcode with `BLOCKSMITH_CURSEFORGE_API_KEY=<key>`, or pass `BLOCKSMITH_CURSEFORGE_API_KEY=<key>` when building with `scripts/package_release.sh`.
- Some CurseForge mods mark redistribution disabled (`downloadUrl: null`); Blocksmith opens the official download prompt rather than bypassing creator distribution flags.

---

## 5. Logs, Crash Reports & Storage Locations

- **Live Console & Export:** Open **Console** (`⇧⌘C`) in Blocksmith to filter `DEBUG` / `INFO` / `WARN` / `ERROR` output, use **Open Crash Report** on non-zero exits, or **Export Logs**.
- **Launcher data root:** `~/Library/Application Support/Blocksmith/`
  - `config/` — `settings.json`, `accounts.json`
  - `instances/<UUID>/` — isolated `minecraft/` (`saves/`, `mods/`, `config/`, `resourcepacks/`, `shaderpacks/`), `logs/`, and `instance.json`
  - `assets/`, `libraries/`, `versions/` — shared SHA-1 verified artifacts
  - `staging/` — temporary download/extraction staging (automatically cleaned at startup)
