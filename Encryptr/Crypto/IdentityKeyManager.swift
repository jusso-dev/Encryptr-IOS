import CryptoKit
import Foundation

/// The user's cryptographic identity, generated on first launch:
///  - Ed25519 signing key (authenticating payloads to the backend)
///  - X25519 key agreement key (future shared conversations / multi-device)
///
/// Curve25519 keys cannot be generated inside the Secure Enclave (it is
/// P-256 only), so private halves live in the Keychain as device-only items.
/// They are never serialized anywhere else and never leave the device.
struct IdentityKeyManager: Sendable {
    private enum Keys {
        static let signing = "identity.ed25519.private"
        static let agreement = "identity.x25519.private"
    }

    private let secrets: any SecretStore

    init(secrets: any SecretStore) {
        self.secrets = secrets
    }

    /// Idempotent: creates both key pairs if absent, no-op otherwise.
    @discardableResult
    func ensureIdentity() throws -> IdentityPublicKeys {
        let signing: Curve25519.Signing.PrivateKey
        if let data = try secrets.data(for: Keys.signing) {
            signing = try Curve25519.Signing.PrivateKey(rawRepresentation: data)
        } else {
            signing = Curve25519.Signing.PrivateKey()
            try secrets.set(signing.rawRepresentation, for: Keys.signing)
        }

        let agreement: Curve25519.KeyAgreement.PrivateKey
        if let data = try secrets.data(for: Keys.agreement) {
            agreement = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: data)
        } else {
            agreement = Curve25519.KeyAgreement.PrivateKey()
            try secrets.set(agreement.rawRepresentation, for: Keys.agreement)
        }

        return IdentityPublicKeys(
            signingPublicKey: signing.publicKey.rawRepresentation,
            agreementPublicKey: agreement.publicKey.rawRepresentation
        )
    }

    /// Signs data with the identity key (e.g. attesting uploads).
    func sign(_ data: Data) throws -> Data {
        guard let raw = try secrets.data(for: Keys.signing) else {
            throw IdentityError.identityMissing
        }
        let key = try Curve25519.Signing.PrivateKey(rawRepresentation: raw)
        return try key.signature(for: data)
    }

    /// Public halves only — safe to export and show in Settings.
    func publicKeys() throws -> IdentityPublicKeys {
        try ensureIdentity()
    }

    func destroyIdentity() throws {
        try secrets.removeData(for: Keys.signing)
        try secrets.removeData(for: Keys.agreement)
    }
}

struct IdentityPublicKeys: Sendable, Equatable {
    let signingPublicKey: Data
    let agreementPublicKey: Data
}

enum IdentityError: LocalizedError {
    case identityMissing

    var errorDescription: String? {
        "Device identity keys are missing. Restart the app to regenerate them."
    }
}
