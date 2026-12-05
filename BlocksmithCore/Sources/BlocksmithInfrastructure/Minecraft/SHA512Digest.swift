import CryptoKit
import Foundation

/// Computes SHA-512 hex digests for verifying Modrinth and modpack file checksums.
enum SHA512Digest: Sendable {
    static func hex(of data: Data) -> String {
        let digest = SHA512.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
