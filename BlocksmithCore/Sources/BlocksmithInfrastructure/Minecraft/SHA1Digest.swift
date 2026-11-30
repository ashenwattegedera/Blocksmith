import CryptoKit
import Foundation

/// Computes SHA-1 hex digests strictly for verifying Mojang/Modrinth metadata and artifact checksums.
enum SHA1Digest: Sendable {
    static func hex(of data: Data) -> String {
        let digest = Insecure.SHA1.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
