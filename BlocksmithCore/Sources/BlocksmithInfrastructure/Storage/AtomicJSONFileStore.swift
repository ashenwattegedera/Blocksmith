import Foundation
import BlocksmithDomain

/// Performs schema-checked, atomic JSON and raw data file reads and writes.
struct AtomicJSONFileStore: Sendable {
    private struct SchemaEnvelope: Decodable {
        let schemaVersion: Int
    }

    func read<T: Decodable>(
        _ type: T.Type,
        from url: URL,
        maxSchemaVersion: Int
    ) throws -> T {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw StorageError.ioFailure(path: url.path, reason: error.localizedDescription)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let envelope: SchemaEnvelope
        do {
            envelope = try decoder.decode(SchemaEnvelope.self, from: data)
        } catch {
            throw StorageError.corruptJSON(path: url.path, reason: error.localizedDescription)
        }

        guard envelope.schemaVersion >= 1, envelope.schemaVersion <= maxSchemaVersion else {
            throw StorageError.unsupportedSchemaVersion(
                found: envelope.schemaVersion,
                supported: maxSchemaVersion
            )
        }

        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw StorageError.corruptJSON(path: url.path, reason: error.localizedDescription)
        }
    }

    func write<T: Encodable>(
        _ value: T,
        to url: URL,
        fileManager: FileManager = .default
    ) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        let data: Data
        do {
            data = try encoder.encode(value)
        } catch {
            throw StorageError.ioFailure(path: url.path, reason: error.localizedDescription)
        }

        try writeRawData(data, to: url, fileManager: fileManager)
    }

    func writeRawData(
        _ data: Data,
        to url: URL,
        fileManager: FileManager = .default
    ) throws {
        let parentDirectory = url.deletingLastPathComponent()
        do {
            try fileManager.createDirectory(at: parentDirectory, withIntermediateDirectories: true)
        } catch {
            throw StorageError.ioFailure(path: parentDirectory.path, reason: error.localizedDescription)
        }

        let tempURL = parentDirectory.appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        do {
            try data.write(to: tempURL, options: .atomic)
            if fileManager.fileExists(atPath: url.path) {
                _ = try fileManager.replaceItemAt(url, withItemAt: tempURL)
            } else {
                try fileManager.moveItem(at: tempURL, to: url)
            }
        } catch {
            try? fileManager.removeItem(at: tempURL)
            throw StorageError.ioFailure(path: url.path, reason: error.localizedDescription)
        }
    }
}
