import Foundation
import BlocksmithDomain

/// Shared helper handling Forge & NeoForge installer JAR validation, extraction,
/// profile parsing, bundled Maven copying, and Java processor execution.
struct ForgeInstallerSupport: Sendable {
    private let httpClient: HTTPClient
    private let javaResolver: JavaRuntimeResolving
    private let subprocessRunner: SubprocessRunning
    private let unzipExecutableURL: URL
    private let logger: AppLogging

    init(
        httpClient: HTTPClient,
        javaResolver: JavaRuntimeResolving,
        subprocessRunner: SubprocessRunning = FoundationSubprocessRunner(),
        unzipExecutableURL: URL = URL(fileURLWithPath: "/usr/bin/unzip"),
        logger: AppLogging
    ) {
        self.httpClient = httpClient
        self.javaResolver = javaResolver
        self.subprocessRunner = subprocessRunner
        self.unzipExecutableURL = unzipExecutableURL
        self.logger = logger
    }

    func prepareInstallerArchive(
        loader: LoaderConfiguration.LoaderType,
        installerURL: URL,
        installerFileName: String,
        expectedGameVersion: String,
        requestedVersion: String,
        stagingDirectoryURL: URL
    ) async throws -> LoaderPreparedInstallation {
        let response = try await httpClient.data(for: HTTPRequest(url: installerURL))
        if response.statusCode == 404 {
            throw LoaderError.loaderVersionNotFound(
                loader: loader,
                version: requestedVersion,
                gameVersion: expectedGameVersion
            )
        }
        guard (200..<300).contains(response.statusCode) else {
            throw LoaderError.httpFailure(loader: loader, statusCode: response.statusCode)
        }

        // The installer's processors are executed as code, so the archive must match the
        // checksum published next to it on the Maven repository before it is extracted.
        try await verifyPublishedSHA1(
            of: response.data,
            artifactURL: installerURL,
            artifactName: installerFileName,
            loader: loader
        )

        let installerArchiveURL = stagingDirectoryURL.appendingPathComponent(installerFileName, isDirectory: false)
        let extractedDirURL = stagingDirectoryURL.appendingPathComponent("installer", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: stagingDirectoryURL, withIntermediateDirectories: true)
            try response.data.write(to: installerArchiveURL, options: .atomic)
        } catch {
            throw LoaderError.installerExecutionFailed(loader: loader, reason: error.localizedDescription)
        }

        try await validateAndExtractArchive(installerArchiveURL, into: extractedDirURL, loader: loader)

        let installProfileURL = extractedDirURL.appendingPathComponent("install_profile.json", isDirectory: false)
        guard FileManager.default.fileExists(atPath: installProfileURL.path) else {
            throw LoaderError.invalidMetadata(loader: loader, reason: "Installer archive missing install_profile.json.")
        }

        let decoder = MojangJSONDecoder.makeDecoder()
        let installProfile: ForgeInstallProfile
        do {
            let profileData = try Data(contentsOf: installProfileURL)
            installProfile = try decoder.decode(ForgeInstallProfile.self, from: profileData)
        } catch {
            throw LoaderError.invalidMetadata(loader: loader, reason: "Failed to parse install_profile.json: \(error.localizedDescription)")
        }

        let trimmedJSON = installProfile.json?.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let relativeVersionJSONPath = (trimmedJSON?.isEmpty == false) ? trimmedJSON! : "version.json"
        guard ArchivePathValidator.isSafeRelativePath(relativeVersionJSONPath) else {
            throw LoaderError.invalidMetadata(loader: loader, reason: "Unsafe version JSON path \(relativeVersionJSONPath).")
        }
        let versionJSONURL = relativeVersionJSONPath
            .split(separator: "/")
            .map(String.init)
            .reduce(extractedDirURL) { $0.appendingPathComponent($1) }

        guard FileManager.default.fileExists(atPath: versionJSONURL.path) else {
            throw LoaderError.invalidMetadata(loader: loader, reason: "Installer archive missing \(relativeVersionJSONPath).")
        }

        let childMetadata: MinecraftVersionMetadata
        do {
            let versionData = try Data(contentsOf: versionJSONURL)
            childMetadata = try decoder.decode(MinecraftVersionMetadata.self, from: versionData)
        } catch {
            throw LoaderError.invalidMetadata(loader: loader, reason: "Failed to parse \(relativeVersionJSONPath): \(error.localizedDescription)")
        }

        let extraLibraries: [ResolvedLibrary]
        if installProfile.libraries.isEmpty {
            extraLibraries = []
        } else {
            let processorProfile = MinecraftVersionMetadata(
                id: installProfile.version,
                mainClass: childMetadata.mainClass ?? "forge.installer",
                libraries: installProfile.libraries
            )
            extraLibraries = try MinecraftVersionMerger.merge(
                chain: [processorProfile],
                in: .macOSAppleSilicon
            ).libraries
        }

        let requiredJava = childMetadata.javaVersion?.majorVersion ?? 21
        let context = LoaderPostInstallContext(
            installProfile: installProfile,
            extractedInstallerDirectoryURL: extractedDirURL,
            requiredJavaMajorVersion: requiredJava
        )

        return LoaderPreparedInstallation(
            childMetadata: childMetadata,
            extraLibraries: extraLibraries,
            postInstallContext: context
        )
    }

    func finalizeInstaller(
        _ prepared: LoaderPreparedInstallation,
        loader: LoaderConfiguration.LoaderType,
        clientJARURL: URL,
        librariesRootURL: URL
    ) async throws {
        guard let context = prepared.postInstallContext else {
            return
        }

        try copyBundledMavenDirectoryIfPresent(
            from: context.extractedInstallerDirectoryURL,
            to: librariesRootURL,
            loader: loader
        )

        let invocations = try ForgeProcessorResolver.resolveClientProcessors(
            from: context.installProfile,
            clientJARURL: clientJARURL,
            librariesRootURL: librariesRootURL,
            extractedInstallerDirectoryURL: context.extractedInstallerDirectoryURL
        )

        guard !invocations.isEmpty else {
            return
        }

        let javaRuntime = try await javaResolver.resolveRuntime(
            requiredMajorVersion: context.requiredJavaMajorVersion,
            overridePath: nil
        )

        for invocation in invocations {
            let jarURL = appendRelativePath(invocation.jarCoordinate.relativePath, to: librariesRootURL)
            guard FileManager.default.fileExists(atPath: jarURL.path) else {
                throw LoaderError.installerExecutionFailed(
                    loader: loader,
                    reason: "Missing processor JAR at \(jarURL.path)"
                )
            }

            let mainClass = try await readMainClass(fromJARAt: jarURL, loader: loader)
            var classpathEntries = [jarURL.path]
            for cpCoord in invocation.classpathCoordinates {
                let cpURL = appendRelativePath(cpCoord.relativePath, to: librariesRootURL)
                guard FileManager.default.fileExists(atPath: cpURL.path) else {
                    throw LoaderError.installerExecutionFailed(
                        loader: loader,
                        reason: "Missing processor dependency JAR at \(cpURL.path)"
                    )
                }
                classpathEntries.append(cpURL.path)
            }

            var arguments = ["-cp", classpathEntries.joined(separator: ":"), mainClass]
            arguments.append(contentsOf: invocation.arguments)

            logger.info(
                "Executing \(loader.displayName) processor \(invocation.jarCoordinate.group):\(invocation.jarCoordinate.artifact):\(invocation.jarCoordinate.version) (\(mainClass))",
                category: .loaders
            )
            let result = try await subprocessRunner.run(
                executableURL: javaRuntime.executableURL,
                arguments: arguments,
                workingDirectoryURL: context.extractedInstallerDirectoryURL
            )
            guard result.exitCode == 0 else {
                let details = [result.stderr, result.stdout]
                    .joined(separator: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                throw LoaderError.installerExecutionFailed(
                    loader: loader,
                    reason: details.isEmpty
                        ? "Processor \(mainClass) exited with code \(result.exitCode)."
                        : details
                )
            }

            try verifyProcessorOutputs(invocation.outputs, mainClass: mainClass, loader: loader)
        }
    }

    // MARK: - Integrity

    /// Downloads `<artifactURL>.sha1` and compares it against the SHA-1 of `data`.
    ///
    /// Fails closed: a missing or malformed checksum file is treated as an integrity failure.
    private func verifyPublishedSHA1(
        of data: Data,
        artifactURL: URL,
        artifactName: String,
        loader: LoaderConfiguration.LoaderType
    ) async throws {
        let checksumURL = artifactURL.appendingPathExtension("sha1")
        let checksumResponse: HTTPResponse
        do {
            checksumResponse = try await httpClient.data(for: HTTPRequest(url: checksumURL))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw LoaderError.integrityCheckFailed(
                loader: loader,
                artifact: artifactName,
                reason: "Unable to download published checksum: \(error.localizedDescription)"
            )
        }

        guard (200..<300).contains(checksumResponse.statusCode) else {
            throw LoaderError.integrityCheckFailed(
                loader: loader,
                artifact: artifactName,
                reason: "Published checksum unavailable (HTTP \(checksumResponse.statusCode))."
            )
        }

        guard let expectedSHA1 = Self.parseSHA1ChecksumFile(checksumResponse.data) else {
            throw LoaderError.integrityCheckFailed(
                loader: loader,
                artifact: artifactName,
                reason: "Published checksum file is malformed."
            )
        }

        let actualSHA1 = SHA1Digest.hex(of: data)
        guard actualSHA1 == expectedSHA1 else {
            throw LoaderError.integrityCheckFailed(
                loader: loader,
                artifact: artifactName,
                reason: "Expected SHA-1 \(expectedSHA1) but downloaded \(actualSHA1)."
            )
        }
    }

    /// Verifies every declared processor output exists and matches its expected SHA-1.
    private func verifyProcessorOutputs(
        _ outputs: [String: String],
        mainClass: String,
        loader: LoaderConfiguration.LoaderType
    ) throws {
        for (outputPath, expectedSHA1) in outputs.sorted(by: { $0.key < $1.key }) {
            let outputURL = URL(fileURLWithPath: outputPath)
            guard let data = try? Data(contentsOf: outputURL) else {
                throw LoaderError.integrityCheckFailed(
                    loader: loader,
                    artifact: outputURL.lastPathComponent,
                    reason: "Processor \(mainClass) did not produce \(outputPath)."
                )
            }
            let actualSHA1 = SHA1Digest.hex(of: data)
            guard actualSHA1 == expectedSHA1 else {
                throw LoaderError.integrityCheckFailed(
                    loader: loader,
                    artifact: outputURL.lastPathComponent,
                    reason: "Processor \(mainClass) output expected SHA-1 \(expectedSHA1) but produced \(actualSHA1)."
                )
            }
        }
    }

    /// Parses a Maven `.sha1` file (`<hex>` or `<hex>  <filename>`) into a lowercase 40-character digest.
    static func parseSHA1ChecksumFile(_ data: Data) -> String? {
        guard let text = String(data: data, encoding: .utf8),
              let token = text.split(whereSeparator: { $0.isWhitespace }).first else {
            return nil
        }
        let digest = token.lowercased()
        guard digest.count == 40, digest.allSatisfy(\.isHexDigit) else {
            return nil
        }
        return digest
    }

    private func validateAndExtractArchive(
        _ archiveURL: URL,
        into destinationURL: URL,
        loader: LoaderConfiguration.LoaderType
    ) async throws {
        let namesResult = try await subprocessRunner.run(
            executableURL: unzipExecutableURL,
            arguments: ["-Z", "-1", archiveURL.path],
            workingDirectoryURL: nil
        )
        guard namesResult.exitCode == 0 else {
            throw LoaderError.installerExecutionFailed(
                loader: loader,
                reason: "Failed to inspect installer archive \(archiveURL.lastPathComponent)."
            )
        }

        let entryPaths = namesResult.stdout.split(whereSeparator: \.isNewline).map(String.init)
        do {
            try ArchivePathValidator.validateEntryPaths(entryPaths)
            let infoResult = try await subprocessRunner.run(
                executableURL: unzipExecutableURL,
                arguments: ["-Z", archiveURL.path],
                workingDirectoryURL: nil
            )
            if infoResult.exitCode == 0 {
                try ArchivePathValidator.validateZipInfoListing(infoResult.stdout)
            }
            try FileManager.default.createDirectory(at: destinationURL, withIntermediateDirectories: true)
        } catch {
            throw LoaderError.installerExecutionFailed(loader: loader, reason: error.localizedDescription)
        }

        let extractResult = try await subprocessRunner.run(
            executableURL: unzipExecutableURL,
            arguments: ["-q", "-o", archiveURL.path, "-d", destinationURL.path],
            workingDirectoryURL: nil
        )
        guard extractResult.exitCode == 0 else {
            let reason = [extractResult.stderr, extractResult.stdout]
                .joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw LoaderError.installerExecutionFailed(
                loader: loader,
                reason: reason.isEmpty ? "Failed to unpack installer archive." : reason
            )
        }
    }

    private func copyBundledMavenDirectoryIfPresent(
        from installerDirectoryURL: URL,
        to librariesRootURL: URL,
        loader: LoaderConfiguration.LoaderType
    ) throws {
        let bundledMavenURL = installerDirectoryURL.appendingPathComponent("maven", isDirectory: true)
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: bundledMavenURL.path),
              let enumerator = fileManager.enumerator(
                  at: bundledMavenURL,
                  includingPropertiesForKeys: [.isRegularFileKey],
                  options: [.skipsHiddenFiles]
              )
        else {
            return
        }

        for case let sourceURL as URL in enumerator {
            let values = try sourceURL.resourceValues(forKeys: [.isRegularFileKey])
            guard values.isRegularFile == true else { continue }

            let basePath = bundledMavenURL.standardizedFileURL.path
            let fullPath = sourceURL.standardizedFileURL.path
            guard fullPath.hasPrefix(basePath + "/") else { continue }
            let relativePath = String(fullPath.dropFirst(basePath.count + 1))

            let destinationURL = appendRelativePath(relativePath, to: librariesRootURL)
            do {
                try fileManager.createDirectory(
                    at: destinationURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                if fileManager.fileExists(atPath: destinationURL.path) {
                    try fileManager.removeItem(at: destinationURL)
                }
                try fileManager.copyItem(at: sourceURL, to: destinationURL)
            } catch {
                throw LoaderError.installerExecutionFailed(loader: loader, reason: error.localizedDescription)
            }
        }
    }

    private func readMainClass(
        fromJARAt jarURL: URL,
        loader: LoaderConfiguration.LoaderType
    ) async throws -> String {
        let result = try await subprocessRunner.run(
            executableURL: unzipExecutableURL,
            arguments: ["-p", jarURL.path, "META-INF/MANIFEST.MF"],
            workingDirectoryURL: nil
        )
        guard result.exitCode == 0 else {
            throw LoaderError.installerExecutionFailed(
                loader: loader,
                reason: "Failed to read META-INF/MANIFEST.MF from \(jarURL.lastPathComponent)."
            )
        }

        let normalized = result.stdout
            .replacingOccurrences(of: "\r\n ", with: "")
            .replacingOccurrences(of: "\n ", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")

        for line in normalized.split(separator: "\n") {
            let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            if parts[0].trimmingCharacters(in: .whitespaces).caseInsensitiveCompare("Main-Class") == .orderedSame {
                let mainClass = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                if !mainClass.isEmpty {
                    return mainClass
                }
            }
        }

        throw LoaderError.installerExecutionFailed(
            loader: loader,
            reason: "Processor JAR \(jarURL.lastPathComponent) manifest does not specify Main-Class."
        )
    }

    private func appendRelativePath(_ relativePath: String, to baseURL: URL) -> URL {
        relativePath
            .split(separator: "/")
            .map(String.init)
            .reduce(baseURL) { $0.appendingPathComponent($1) }
    }
}
