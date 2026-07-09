import CryptoKit
import Foundation

/// Issues and stores the per-conversation AES-256 keys. Every key is
/// wrapped (AES-GCM) with the device master key before it touches the
/// Keychain, so raw conversation keys exist only in memory.
struct ConversationKeyStore: Sendable {
    private let secrets: any SecretStore
    private let engine: any CryptoEngine
    private let masterKeyProvider: MasterKeyProvider

    init(secrets: any SecretStore, engine: any CryptoEngine, masterKeyProvider: MasterKeyProvider) {
        self.secrets = secrets
        self.engine = engine
        self.masterKeyProvider = masterKeyProvider
    }

    private func storageKey(for conversationID: UUID) -> String {
        "conversation.key.\(conversationID.uuidString)"
    }

    /// Fetches the conversation key, creating one on first use.
    func key(for conversationID: UUID) throws -> SymmetricKey {
        let master = try masterKeyProvider.masterKey()
        if let wrapped = try secrets.data(for: storageKey(for: conversationID)) {
            let raw = try engine.open(wrapped, with: master)
            return SymmetricKey(data: raw)
        }
        let key = engine.makeKey()
        let wrapped = try engine.seal(key.rawData, with: master)
        try secrets.set(wrapped, for: storageKey(for: conversationID))
        return key
    }

    /// Destroys the key. All ciphertext for the conversation becomes
    /// unreadable — this is the cryptographic half of "delete conversation".
    func deleteKey(for conversationID: UUID) throws {
        try secrets.removeData(for: storageKey(for: conversationID))
    }
}
