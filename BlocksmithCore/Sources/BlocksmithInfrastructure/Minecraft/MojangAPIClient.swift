import Foundation
import BlocksmithDomain

/// Retrieves and caches Mojang `version_manifest_v2.json`, version JSONs, and asset indexes with SHA-1 verification.
public actor MojangAPIClient: MinecraftMetadataProviding {
    public static let defaultManifestURL = URL(
        string: "https://piston-meta.mojang.com/mc/game/version_manifest_v2.json"
    )!

    private let httpClient: HTTPClient
    private let paths: StoragePaths
    private let logger: AppLogging
    private let manifestURL: URL
    private let fileStore = AtomicJSONFileStore()

    public init(
        httpClient: HTTPClient,
        paths: StoragePaths,
        logger: AppLogging,
        manifestURL: URL = MojangAPIClient.defaultManifestURL
    ) {
        self.httpClient = httpClient
        self.paths = paths
        self.logger = logger
        self.manifestURL = manifestURL
    }

    public func fetchVersionManifest(forceRefresh: Bool = false) async throws -> VersionManifest {
        let cacheURL = paths.cacheDirectory.appendingPathComponent("version_manifest_v2.json", isDirectory: false)
        let decoder = MojangJSONDecoder.makeDecoder()

        if !forceRefresh,
           let cachedData = try? Data(contentsOf: cacheURL),
           let cachedManifest = try? decoder.decode(VersionManifest.self, from: cachedData) {
            return cachedManifest
        }

        let response = try await performGET(url: manifestURL)
        let manifest: VersionManifest
        do {
            manifest = try decoder.decode(VersionManifest.self, from: response.data)
        } catch {
            throw MinecraftError.invalidMetadata(versionID: "manifest", reason: error.localizedDescription)
        }

        try fileStore.writeRawData(response.data, to: cacheURL)
        logger.info("Cached Mojang version manifest (\(manifest.versions.count) versions)", category: .minecraft)
        return manifest
    }

    public func fetchVersionMetadata(id: String, forceRefresh: Bool = false) async throws -> MinecraftVersionMetadata {
        let manifest = try await fetchVersionManifest(forceRefresh: forceRefresh)
        guard let summary = manifest.version(id: id) else {
            throw MinecraftError.versionNotFound(id)
        }

        let versionDir = paths.versionsDirectory.appendingPathComponent(id, isDirectory: true)
        let cacheURL = versionDir.appendingPathComponent("\(id).json", isDirectory: false)
        let decoder = MojangJSONDecoder.makeDecoder()
        let expectedSHA1 = summary.sha1.lowercased()

        if !forceRefresh,
           let cachedData = try? Data(contentsOf: cacheURL),
           SHA1Digest.hex(of: cachedData) == expectedSHA1,
           let cachedMetadata = try? decoder.decode(MinecraftVersionMetadata.self, from: cachedData) {
            return cachedMetadata
        }

        let response = try await performGET(url: summary.url)
        let actualSHA1 = SHA1Digest.hex(of: response.data)
        guard actualSHA1 == expectedSHA1 else {
            throw MinecraftError.checksumMismatch(expected: expectedSHA1, actual: actualSHA1)
        }

        let metadata: MinecraftVersionMetadata
        do {
            metadata = try decoder.decode(MinecraftVersionMetadata.self, from: response.data)
        } catch {
            throw MinecraftError.invalidMetadata(versionID: id, reason: error.localizedDescription)
        }

        try fileStore.writeRawData(response.data, to: cacheURL)
        logger.info("Cached verified Mojang version JSON for \(id)", category: .minecraft)
        return metadata
    }

    public func fetchAssetIndex(for reference: AssetIndexReference) async throws -> AssetIndex {
        let cacheURL = paths.assetIndexesDirectory.appendingPathComponent("\(reference.id).json", isDirectory: false)
        let decoder = MojangJSONDecoder.makeDecoder()
        let expectedSHA1 = reference.sha1.lowercased()

        if let cachedData = try? Data(contentsOf: cacheURL),
           SHA1Digest.hex(of: cachedData) == expectedSHA1,
           let cachedIndex = try? decoder.decode(AssetIndex.self, from: cachedData) {
            return cachedIndex
        }

        let response = try await performGET(url: reference.url)
        let actualSHA1 = SHA1Digest.hex(of: response.data)
        guard actualSHA1 == expectedSHA1 else {
            throw MinecraftError.checksumMismatch(expected: expectedSHA1, actual: actualSHA1)
        }

        let assetIndex: AssetIndex
        do {
            assetIndex = try decoder.decode(AssetIndex.self, from: response.data)
        } catch {
            throw MinecraftError.invalidMetadata(versionID: reference.id, reason: error.localizedDescription)
        }

        try fileStore.writeRawData(response.data, to: cacheURL)
        logger.info("Cached verified asset index \(reference.id) (\(assetIndex.objects.count) objects)", category: .minecraft)
        return assetIndex
    }

    private func performGET(url: URL) async throws -> HTTPResponse {
        let response = try await httpClient.data(for: HTTPRequest(url: url))
        guard (200...299).contains(response.statusCode) else {
            throw MinecraftError.httpStatusError(url: url.absoluteString, statusCode: response.statusCode)
        }
        return response
    }
}
