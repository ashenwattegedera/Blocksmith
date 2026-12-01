import CryptoKit
import Foundation
import Security
import BlocksmithDomain

/// Cryptographic PKCE (RFC 7636 `S256`) and OAuth state generator.
enum PKCEHelper {
    /// Generates a cryptographically random base64url-encoded token with `byteCount` entropy bytes.
    static func generateRandomURLSafeToken(byteCount: Int = 32) throws -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        let status = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
        guard status == errSecSuccess else {
            throw AccountError.keychainError(status: status, operation: "SecRandomCopyBytes")
        }
        return base64URLEncode(Data(bytes))
    }

    /// Computes the RFC 7636 `S256` code challenge (`BASE64URL-ENCODE(SHA256(ASCII(verifier)))`).
    static func codeChallengeS256(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return base64URLEncode(Data(digest))
    }

    static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
