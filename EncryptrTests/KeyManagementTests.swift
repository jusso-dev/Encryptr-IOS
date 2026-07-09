import CryptoKit
import Foundation
import Testing
@testable import Encryptr

@Suite("Master key provider (keychain fallback path)")
struct MasterKeyProviderTests {
    private func makeProvider() -> (MasterKeyProvider, InMemorySecretStore) {
        let secrets = InMemorySecretStore()
        let provider = MasterKeyProvider(
            secrets: secrets,
            engine: AESGCMEngine(),
            secureEnclaveAvailable: false
        )
        return (provider, secrets)
    }

    @Test("master key is stable across calls")
    func stableKey() throws {
        let (provider, _) = makeProvider()
        let first = try provider.masterKey()
        let second = try provider.masterKey()
        #expect(first == second)
    }

    @Test("master key persists via the secret store")
    func persisted() throws {
        let secrets = InMemorySecretStore()
        let engine = AESGCMEngine()
        let a = MasterKeyProvider(secrets: secrets, engine: engine, secureEnclaveAvailable: false)
        let original = try a.masterKey()

        // A fresh provider over the same store must recover the same key.
        let b = MasterKeyProvider(secrets: secrets, engine: engine, secureEnclaveAvailable: false)
        #expect(try b.masterKey() == original)
    }

    @Test("destroy removes key material; next call mints a new key")
    func destroyRotates() throws {
        let (provider, _) = makeProvider()
        let original = try provider.masterKey()

        try provider.destroy()
        let regenerated = try provider.masterKey()

        #expect(original != regenerated)
    }
}

@Suite("Conversation key store")
struct ConversationKeyStoreTests {
    private func makeStore() -> ConversationKeyStore {
        let secrets = InMemorySecretStore()
        let engine = AESGCMEngine()
        let master = MasterKeyProvider(secrets: secrets, engine: engine, secureEnclaveAvailable: false)
        return ConversationKeyStore(secrets: secrets, engine: engine, masterKeyProvider: master)
    }

    @Test("same conversation yields the same key")
    func stablePerConversation() throws {
        let store = makeStore()
        let id = UUID()
        #expect(try store.key(for: id) == store.key(for: id))
    }

    @Test("different conversations get different keys")
    func distinctKeys() throws {
        let store = makeStore()
        #expect(try store.key(for: UUID()) != store.key(for: UUID()))
    }

    @Test("deleting a key makes prior ciphertext unrecoverable")
    func deleteDestroysKey() throws {
        let secrets = InMemorySecretStore()
        let engine = AESGCMEngine()
        let master = MasterKeyProvider(secrets: secrets, engine: engine, secureEnclaveAvailable: false)
        let store = ConversationKeyStore(secrets: secrets, engine: engine, masterKeyProvider: master)

        let id = UUID()
        let key = try store.key(for: id)
        let sealed = try engine.sealString("private message", with: key)

        try store.deleteKey(for: id)

        // A regenerated key cannot open ciphertext sealed under the old one.
        let newKey = try store.key(for: id)
        #expect(throws: CryptoEngineError.self) {
            _ = try engine.open(sealed, with: newKey)
        }
    }
}
