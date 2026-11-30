import Foundation

/// Optional fixed game window dimensions substituted for `${resolution_width}` and `${resolution_height}`.
public struct WindowResolution: Sendable, Equatable {
    public let width: Int
    public let height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

/// Authenticated or offline player identity fields substituted into Minecraft game arguments.
public struct LaunchPlayerProfile: Sendable, Equatable {
    public let playerName: String
    public let uuid: String
    public let accessToken: String
    public let userType: String
    public let xuid: String
    public let clientID: String

    public init(
        playerName: String,
        uuid: String,
        accessToken: String,
        userType: String,
        xuid: String = "",
        clientID: String = ""
    ) {
        self.playerName = playerName
        self.uuid = uuid
        self.accessToken = accessToken
        self.userType = userType
        self.xuid = xuid
        self.clientID = clientID
    }

    /// Deterministic offline placeholder profile used prior to M7 Microsoft OAuth integration.
    public static func offlinePlaceholder(playerName: String = "Player") -> LaunchPlayerProfile {
        LaunchPlayerProfile(
            playerName: playerName,
            uuid: "00000000000000000000000000000000",
            accessToken: "0",
            userType: "legacy",
            xuid: "0",
            clientID: "blocksmith"
        )
    }
}

/// Immutable input context used by `LaunchArgumentBuilder` to construct a `LaunchCommand`.
public struct LaunchContext: Sendable, Equatable {
    public let instance: MinecraftInstance
    public let resolvedVersion: ResolvedMinecraftVersion
    public let javaRuntime: JavaRuntime
    public let player: LaunchPlayerProfile
    public let gameDirectoryURL: URL
    public let assetsRootURL: URL
    public let librariesRootURL: URL
    public let nativesDirectoryURL: URL
    public let classpathEntries: [URL]
    public let launcherName: String
    public let launcherVersion: String
    public let versionType: String
    public let customResolution: WindowResolution?
    public let isDemoUser: Bool

    public init(
        instance: MinecraftInstance,
        resolvedVersion: ResolvedMinecraftVersion,
        javaRuntime: JavaRuntime,
        player: LaunchPlayerProfile = .offlinePlaceholder(),
        gameDirectoryURL: URL,
        assetsRootURL: URL,
        librariesRootURL: URL,
        nativesDirectoryURL: URL,
        classpathEntries: [URL],
        launcherName: String = "Blocksmith",
        launcherVersion: String = "0.5.0",
        versionType: String = "release",
        customResolution: WindowResolution? = nil,
        isDemoUser: Bool = false
    ) {
        self.instance = instance
        self.resolvedVersion = resolvedVersion
        self.javaRuntime = javaRuntime
        self.player = player
        self.gameDirectoryURL = gameDirectoryURL.standardizedFileURL
        self.assetsRootURL = assetsRootURL.standardizedFileURL
        self.librariesRootURL = librariesRootURL.standardizedFileURL
        self.nativesDirectoryURL = nativesDirectoryURL.standardizedFileURL
        self.classpathEntries = classpathEntries.map(\.standardizedFileURL)
        self.launcherName = launcherName
        self.launcherVersion = launcherVersion
        self.versionType = versionType
        self.customResolution = customResolution
        self.isDemoUser = isDemoUser
    }
}

/// Concrete subprocess specification executed directly via `Process` argument arrays (never a shell).
public struct LaunchCommand: Sendable, Equatable {
    public let instanceID: UUID
    public let executableURL: URL
    public let arguments: [String]
    public let workingDirectoryURL: URL
    public let environment: [String: String]
    public let nativesDirectoryURL: URL
    public let javaRuntime: JavaRuntime
    public let resolvedVersionID: String

    public init(
        instanceID: UUID,
        executableURL: URL,
        arguments: [String],
        workingDirectoryURL: URL,
        environment: [String: String] = [:],
        nativesDirectoryURL: URL,
        javaRuntime: JavaRuntime,
        resolvedVersionID: String
    ) {
        self.instanceID = instanceID
        self.executableURL = executableURL.standardizedFileURL
        self.arguments = arguments
        self.workingDirectoryURL = workingDirectoryURL.standardizedFileURL
        self.environment = environment
        self.nativesDirectoryURL = nativesDirectoryURL.standardizedFileURL
        self.javaRuntime = javaRuntime
        self.resolvedVersionID = resolvedVersionID
    }

    /// Returns a copy of `arguments` with `--accessToken` / `--access-token` values masked for safe logging.
    public var redactedArguments: [String] {
        var result: [String] = []
        result.reserveCapacity(arguments.count)
        var redactNext = false

        for arg in arguments {
            if redactNext {
                result.append("[REDACTED]")
                redactNext = false
                continue
            }

            if arg == "--accessToken" || arg == "--access-token" {
                result.append(arg)
                redactNext = true
            } else if arg.hasPrefix("--accessToken=") {
                result.append("--accessToken=[REDACTED]")
            } else if arg.hasPrefix("--access-token=") {
                result.append("--access-token=[REDACTED]")
            } else {
                result.append(arg)
            }
        }
        return result
    }
}

/// Output stream source for captured process events.
public enum ProcessOutputStream: String, Sendable, Equatable {
    case stdout
    case stderr
    case system
}

/// Lifecycle and live log event emitted by a running Minecraft subprocess.
public enum ProcessEvent: Sendable, Equatable {
    case started(instanceID: UUID, processIdentifier: Int32, timestamp: Date)
    case output(instanceID: UUID, stream: ProcessOutputStream, line: String, timestamp: Date)
    case exited(instanceID: UUID, exitCode: Int32, crashReportURL: URL?, timestamp: Date)
}

/// Snapshot metadata for an actively tracked game subprocess.
public struct RunningProcessInfo: Sendable, Equatable, Identifiable {
    public var id: UUID { instanceID }
    public let instanceID: UUID
    public let processIdentifier: Int32
    public let startedAt: Date
    public let executablePath: String

    public init(
        instanceID: UUID,
        processIdentifier: Int32,
        startedAt: Date,
        executablePath: String
    ) {
        self.instanceID = instanceID
        self.processIdentifier = processIdentifier
        self.startedAt = startedAt
        self.executablePath = executablePath
    }
}
