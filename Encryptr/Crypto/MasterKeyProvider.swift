import CryptoKit
import Foundation

/// Owns the device master key that wraps every conversation key.
///
/// Secure Enclave cannot hold raw symmetric keys or Curve25519 keys — it only
/// generates P-256 keys. So the hardware-backed design is:
///
///   1. Generate a P-256 key agreement key *inside* the enclave.
///   2. Generate a software ephemeral P-256 key pair.
///   3. ECDH(enclave key, ephemeral public) → HKDF → wrapping key.
///   4. Master key is stored AES-GCM-encrypted under that wrapping key.
///
/// Unwrapping requires the enclave to perform the ECDH again, so the master
/// key is unreadable without this physical device. Devices without an
/// enclave (and the simulator) fall back to storing the master key directly
/// in the Keychain with `ThisDeviceOnly` protection.
struct MasterKeyProvider: Sendable {
    private enum Keys {
        static let enclavePrivateKey = "master.enclave.privatekey"
        static let ephemeralPublicKey = "master.ephemeral.publickey"
        static let wrappedMasterKey = "master.key.wrapped"
        static let plainMasterKey = "master.key.keychain"
    }

    private static let hkdfInfo = Data("encryptr.masterkey.wrap.v1".utf8)

    private let secrets: any SecretStore
    private let engine: any CryptoEngine
    private let secureEnclaveAvailable: Bool

    init(
        secrets: any SecretStore,
        engine: any CryptoEngine,
        secureEnclaveAvailable: Bool = SecureEnclave.isAvailable
    ) {
        self.secrets = secrets
        self.engine = engine
        self.secureEnclaveAvailable = secureEnclaveAvailable
    }

    /// Returns the master key, creating and persisting it on first call.
    func masterKey() throws -> SymmetricKey {
        if secureEnclaveAvailable {
            return try enclaveBackedMasterKey()
        }
        return try keychainMasterKey()
    }

    /// Removes all master key material. Conversation keys wrapped by it
    /// become permanently unreadable — used by "Delete Local Data".
    func destroy() throws {
        try secrets.removeData(for: Keys.enclavePrivateKey)
        try secrets.removeData(for: Keys.ephemeralPublicKey)
        try secrets.removeData(for: Keys.wrappedMasterKey)
        try secrets.removeData(for: Keys.plainMasterKey)
    }

    // MARK: - Secure Enclave path

    private func enclaveBackedMasterKey() throws -> SymmetricKey {
        if let keyData = try secrets.data(for: Keys.enclavePrivateKey),
           let publicData = try secrets.data(for: Keys.ephemeralPublicKey),
           let wrapped = try secrets.data(for: Keys.wrappedMasterKey) {
            let enclaveKey = try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: keyData)
            let ephemeralPublic = try P256.KeyAgreement.PublicKey(rawRepresentation: publicData)
            let wrappingKey = try deriveWrappingKey(enclaveKey: enclaveKey, ephemeralPublic: ephemeralPublic)
            let raw = try engine.open(wrapped, with: wrappingKey)
            return SymmetricKey(data: raw)
        }

        // First launch: mint everything.
        let enclaveKey = try SecureEnclave.P256.KeyAgreement.PrivateKey()
        let ephemeral = P256.KeyAgreement.PrivateKey()
        let wrappingKey = try deriveWrappingKey(enclaveKey: enclaveKey, ephemeralPublic: ephemeral.publicKey)

        let master = engine.makeKey()
        let wrapped = try engine.seal(master.rawData, with: wrappingKey)

        try secrets.set(enclaveKey.dataRepresentation, for: Keys.enclavePrivateKey)
        try secrets.set(ephemeral.publicKey.rawRepresentation, for: Keys.ephemeralPublicKey)
        try secrets.set(wrapped, for: Keys.wrappedMasterKey)
        return master
    }

    private func deriveWrappingKey(
        enclaveKey: SecureEnclave.P256.KeyAgreement.PrivateKey,
        ephemeralPublic: P256.KeyAgreement.PublicKey
    ) throws -> SymmetricKey {
        let shared = try enclaveKey.sharedSecretFromKeyAgreement(with: ephemeralPublic)
        return shared.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: Data(),
            sharedInfo: Self.hkdfInfo,
            outputByteCount: 32
        )
    }

    // MARK: - Keychain fallback

    private func keychainMasterKey() throws -> SymmetricKey {
        if let raw = try secrets.data(for: Keys.plainMasterKey) {
            return SymmetricKey(data: raw)
        }
        let master = engine.makeKey()
        try secrets.set(master.rawData, for: Keys.plainMasterKey)
        return master
    }
}
