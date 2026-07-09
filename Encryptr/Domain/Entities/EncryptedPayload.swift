import Foundation

/// AES-GCM sealed box in transportable form. This is the only message shape
/// the persistence layer and backend ever see.
struct EncryptedPayload: Codable, Hashable, Sendable {
    /// Combined nonce + ciphertext + tag, as produced by AES.GCM.SealedBox.
    var combined: Data
    /// Key identifier so payloads survive future key rotation.
    var keyID: UUID
}
