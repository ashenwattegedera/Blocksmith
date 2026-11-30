# Blocksmith Data Format & Storage Specification

**Version:** 1.0  
**Date:** 2026-11-30  
**Storage Root (Default):** `~/Library/Application Support/Blocksmith/`

---

## 1. Application Support Directory Layout

Blocksmith uses macOS's standard Application Support container (`FileManager.SearchPathDirectory.applicationSupportDirectory` + `/Blocksmith`). Users may optionally configure a custom storage root in Settings (stored as a pointer in `UserDefaults` / `config/settings.json`).

```text
~/Library/Application Support/Blocksmith/
├── config/
│   ├── settings.json                   # Global launcher preferences
│   └── accounts.json                   # Non-secret Minecraft account profile metadata
├── instances/
│   └── <instance-uuid-or-slug>/        # One directory per instance
│       ├── instance.json               # Instance configuration & metadata (schemaVersion: 1)
│       ├── metadata/                   # Resolved version & loader metadata profiles
│       │   ├── version.json            # Merged Mojang + loader profile snapshot
│       │   └── natives/                # Extracted native .dylib libraries for this instance
│       ├── logs/                       # Per-instance launcher & game stdout/stderr logs
│       └── minecraft/                  # Game working directory (relativeGameDirectory)
│           ├── mods/
│           ├── config/
│           ├── saves/
│           ├── resourcepacks/
│           └── shaderpacks/
├── assets/
│   ├── indexes/
│   │   └── <asset-index-id>.json       # e.g. 17.json
│   └── objects/
│       └── <first-2-hex>/
│           └── <sha1>                  # Content-addressed Minecraft asset objects
├── libraries/
│   └── <group-path>/<artifact>/<version>/<artifact>-<version>[-classifier].jar
├── versions/
│   └── <version-id>/
│       ├── <version-id>.json           # Raw Mojang version metadata JSON
│       └── <version-id>.jar            # Vanilla client JAR
├── cache/
│   ├── version_manifest_v2.json        # Cached Mojang version manifest + ETag metadata
│   └── http/                           # Optional short-lived API response caches (Modrinth/Fabric)
├── logs/
│   └── blocksmith-launcher.log         # Launcher diagnostics export target
└── staging/
    └── <operation-uuid>/               # Temporary in-progress downloads & staged instance builds
```

---

## 2. Schema Versioning & Atomic Persistence

### Schema Versioning Rules

- Every persistent JSON configuration file includes an integer `"schemaVersion"` field at the top level (starting at `1`).
- **Forward Compatibility:** If Blocksmith encounters a `schemaVersion` higher than `currentSchemaVersion`, it refuses to overwrite the file and throws `StorageError.unsupportedSchemaVersion(found:supported:)`, preventing silent data loss when downgrading the app.
- **Migrations:** When upgrading from schema version `N` to `N + 1`, the repository first writes a timestamped backup (`instance.json.vN.bak`) before committing the migrated file.

### Atomic Write Protocol

All JSON writes and verified artifact moves follow an atomic commit sequence:

1. Encode JSON using `JSONEncoder` with `.prettyPrinted`, `.sortedKeys`, and `.iso8601` date encoding.
2. Write bytes to a temporary file in the **same parent directory** (`<filename>.<uuid>.tmp`) so rename/replace stays on the same APFS volume.
3. Call `FileManager.default.replaceItemAt(destinationURL, withItemAt: tempURL)` (or `.write(..., options: .atomic)`).
4. Clean up any leftover `.tmp` file if an error occurs before replacement.

---

## 3. JSON File Schemas

### 3.1 `instances/<id>/instance.json`

Represents a single independent Minecraft instance.

> **Path Portability Rule:** `relativeGameDirectory` is stored relative to the instance root directory (default `"minecraft"`) rather than an absolute machine path. At load time, `InstanceRepository.gameDirectoryURL(for:)` resolves it against the instance directory URL. This keeps instances portable across clones, exports, and storage root moves.

| Field | JSON Type | Required | Default | Description |
| --- | --- | --- | --- | --- |
| `schemaVersion` | `Int` | Yes | `1` | Schema version of this file |
| `id` | `String` (UUID) | Yes | Generated | Unique identifier matching `MinecraftInstance.id` |
| `name` | `String` | Yes | — | User-visible instance name (non-empty) |
| `gameVersion` | `String` | Yes | — | Minecraft version ID (e.g. `"1.21.4"`) |
| `loader` | `Object?` | No | `null` | Optional `LoaderConfiguration` (`{ "type": "fabric", "version": "0.16.9" }`) |
| `javaPath` | `String?` | No | `null` | Optional absolute path to custom `java` executable override |
| `minimumMemoryMB` | `Int` | Yes | `512` | `-Xms` allocation in megabytes |
| `maximumMemoryMB` | `Int` | Yes | `4096` | `-Xmx` allocation in megabytes (`>= minimumMemoryMB`) |
| `jvmArguments` | `[String]` | Yes | `[]` | Additional user-supplied JVM flags |
| `gameArguments` | `[String]` | Yes | `[]` | Additional user-supplied game arguments |
| `relativeGameDirectory` | `String` | Yes | `"minecraft"` | Path relative to the instance folder (must not escape instance root via `..`) |
| `iconName` | `String?` | No | `null` | SF Symbol name or custom icon filename inside the instance folder |
| `createdAt` | `String` (ISO 8601) | Yes | Now | Instance creation timestamp |
| `lastPlayedAt` | `String?` (ISO 8601) | No | `null` | Timestamp of most recent launch |

#### Example `instance.json`

```json
{
  "schemaVersion": 1,
  "id": "8F6A2E3C-9B44-4B1E-8C2A-1A9E7D5C4B01",
  "name": "Fabric Survival",
  "gameVersion": "1.21.4",
  "loader": {
    "type": "fabric",
    "version": "0.16.9"
  },
  "javaPath": null,
  "minimumMemoryMB": 512,
  "maximumMemoryMB": 4096,
  "jvmArguments": [
    "-XX:+UseG1GC"
  ],
  "gameArguments": [],
  "relativeGameDirectory": "minecraft",
  "iconName": "cube.fill",
  "createdAt": "2026-11-30T10:30:00Z",
  "lastPlayedAt": null
}
```

#### `loader.type` Allowed Values

- `"vanilla"`
- `"fabric"`
- `"forge"`
- `"neoforge"`
- `"quilt"`

---

### 3.2 `config/settings.json`

Stores global launcher preferences.

| Field | JSON Type | Required | Default | Description |
| --- | --- | --- | --- | --- |
| `schemaVersion` | `Int` | Yes | `1` | Schema version |
| `defaultMinimumMemoryMB` | `Int` | Yes | `512` | Default `-Xms` for newly created instances |
| `defaultMaximumMemoryMB` | `Int` | Yes | `4096` | Default `-Xmx` for newly created instances |
| `defaultJavaPath` | `String?` | No | `null` | Global preferred Java executable override (`null` = automatic metadata-based detection) |
| `maxConcurrentDownloads` | `Int` | Yes | `8` | Bounded download pool size (`1...16`) |
| `customStorageRootPath` | `String?` | No | `null` | Optional override for shared data/instances root |
| `keepLauncherOpenOnLaunch` | `Bool` | Yes | `true` | Whether main window remains visible after Minecraft starts |
| `showConsoleOnLaunch` | `Bool` | Yes | `false` | Automatically open/focus Console tab when launching |
| `retainedLogFilesPerInstance` | `Int` | Yes | `10` | Maximum archived log files retained per instance |

#### Example `settings.json`

```json
{
  "schemaVersion": 1,
  "defaultMinimumMemoryMB": 512,
  "defaultMaximumMemoryMB": 4096,
  "defaultJavaPath": null,
  "maxConcurrentDownloads": 8,
  "customStorageRootPath": null,
  "keepLauncherOpenOnLaunch": true,
  "showConsoleOnLaunch": false,
  "retainedLogFilesPerInstance": 10
}
```

---

### 3.3 `config/accounts.json` & Keychain Contract

> **Security Invariant:** `accounts.json` stores **non-secret profile metadata only**. OAuth access tokens, refresh tokens, Xbox Live tokens, XSTS tokens, and Minecraft access tokens **never** appear in `accounts.json` or any other JSON file.

| Field | JSON Type | Required | Description |
| --- | --- | --- | --- |
| `schemaVersion` | `Int` | Yes | Schema version (`1`) |
| `activeAccountID` | `String?` (UUID) | No | Currently selected account for launches |
| `accounts` | `[AccountMetadata]` | Yes | List of signed-in profiles |

Each `AccountMetadata` entry contains:
- `id` (`UUID`): Internal Blocksmith account ID
- `minecraftUUID` (`String`): Mojang/Minecraft player UUID (32-char hex or hyphenated)
- `username` (`String`): Player display name
- `accountType` (`String`): `"microsoft"`
- `lastAuthenticatedAt` (`Date`, ISO 8601)
- `tokenExpiresAt` (`Date`, ISO 8601)

#### Example `accounts.json`

```json
{
  "schemaVersion": 1,
  "activeAccountID": "3A4F1020-7B11-4A12-90F4-7E12C9B00112",
  "accounts": [
    {
      "id": "3A4F1020-7B11-4A12-90F4-7E12C9B00112",
      "minecraftUUID": "069a79f444e94726a5befca90e38aaf5",
      "username": "BlocksmithPlayer",
      "accountType": "microsoft",
      "lastAuthenticatedAt": "2026-11-30T10:15:00Z",
      "tokenExpiresAt": "2026-12-01T10:15:00Z"
    }
  ]
}
```

#### macOS Keychain Storage Contract

- **Keychain Class:** `kSecClassGenericPassword`
- **Service (`kSecAttrService`):** `"com.blocksmith.launcher.auth"`
- **Account (`kSecAttrAccount`):** `"account.<UUID>.tokens"` (matching `AccountMetadata.id`)
- **Accessibility (`kSecAttrAccessible`):** `kSecAttrAccessibleAfterFirstUnlock`
- **Stored Payload (JSON-encoded `Data` inside `kSecValueData`):**
  - `microsoftRefreshToken`: `String`
  - `minecraftAccessToken`: `String`
  - `minecraftTokenExpiresAt`: `Date`

---

## 4. Shared Minecraft Cache Layout

### Versions (`versions/`)

- `versions/<id>/<id>.json` — Unmodified Mojang version JSON (verified by `sha1` from `version_manifest_v2.json`).
- `versions/<id>/<id>.jar` — Client JAR downloaded from `downloads.client.url` and verified against `downloads.client.sha1` and `downloads.client.size`.

### Libraries (`libraries/`)

Maven coordinates `<group>:<artifact>:<version>[:<classifier>][@<ext>]` map deterministically to relative paths matching Mojang's `downloads.artifact.path`:

- Example: `com.mojang:brigadier:1.3.10` → `libraries/com/mojang/brigadier/1.3.10/brigadier-1.3.10.jar`
- Native example: `org.lwjgl:lwjgl:3.3.3:natives-macos-arm64` → `libraries/org/lwjgl/lwjgl/3.3.3/lwjgl-3.3.3-natives-macos-arm64.jar`

### Assets (`assets/`)

- `assets/indexes/<assetIndex.id>.json` — Asset index JSON verified against `assetIndex.sha1` & `assetIndex.size`.
- `assets/objects/<first-2-hex>/<sha1>` — Every asset object listed in `objects.<key>.hash` is stored once by its SHA-1 digest, matching Mojang's official launcher layout.

---

## 5. Staging & Crash Recovery Protocol

1. Before starting any multi-file installation or modpack import, `InstallationCoordinator` allocates `staging/<operation-uuid>/`.
2. Partial downloads write to `<operation-uuid>/<file>.part`, undergo SHA-1 + size validation, and move into shared `libraries/` / `assets/` / `versions/` caches immediately upon passing verification (so interrupted runs preserve valid downloaded work).
3. Instance-local directories (`minecraft/`, `metadata/`, `instance.json`) are assembled inside `staging/<operation-uuid>/instance/` and committed atomically once the entire installation pipeline succeeds.
4. On app startup, `StorageMaintenance` removes any `staging/*` directories older than the current session (or left behind without an active operation) so abandoned temporary `.part` files do not accumulate.

---

## 6. Mojang Metadata Reference & Resolution Rules

### `version_manifest_v2.json`

Source: `https://piston-meta.mojang.com/mc/game/version_manifest_v2.json`

- `latest.release` / `latest.snapshot`: Current latest version IDs.
- `versions[]`: Array of `{ id, type, url, time, releaseTime, sha1, complianceLevel }`.

### Version Detail JSON & `inheritsFrom` Merging

When a child profile (such as Fabric) declares `"inheritsFrom": "1.21.4"`:

| Field | Merge Behavior |
| --- | --- |
| `mainClass` | Child overrides parent |
| `libraries` | Child libraries prepended; deduplicated by `group:artifact[:classifier]` (child wins) |
| `arguments.jvm` / `arguments.game` | Parent entries + child entries combined in order |
| `assetIndex` / `downloads` / `javaVersion` | Inherited from parent unless explicitly overridden by child |

### Library & Argument Rule Evaluation (macOS Apple Silicon)

A rule object `{ "action": "allow" | "disallow", "os": { "name": ..., "arch": ..., "version": ... }, "features": { ... } }` is evaluated in order; the last matching rule determines inclusion (default deny when `rules` is non-empty and none match):

- `os.name`: matches `"osx"`
- `os.arch`: matches `"arm64"` when running on Apple Silicon (or `"x86_64"` if explicitly running under an Intel JVM via Rosetta 2)
- `os.version`: regex matched against macOS version string when present
- `features`: matched against launch context (`is_demo_user: false`, `has_custom_resolution`, `has_quick_plays_support`, etc.)

---

## 7. Logging & Diagnostics Storage

- **Structured Runtime Logging:** Apple `OSLog` with subsystem `"com.blocksmith.launcher"` and per-module categories (`App`, `Instances`, `Minecraft`, `Downloads`, `Runtime`, `Launch`, `Authentication`, `Loaders`, `Mods`, `Storage`).
- **Per-Instance Game Logs:** Live `stdout` and `stderr` lines from `Foundation.Process` are timestamped and written to `instances/<id>/logs/latest.log` (rotating previous runs into `<timestamp>.log` up to `retainedLogFilesPerInstance`).
- **Crash Reports:** When a Minecraft process exits with a non-zero status, `LaunchCoordinator` scans `instances/<id>/minecraft/crash-reports/` for files created/modified after the launch timestamp and surfaces them directly in the Console view.
