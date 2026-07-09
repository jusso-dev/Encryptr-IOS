import CryptoKit
import Foundation

/// Client half of the `/chat/stream` transport-encryption protocol.
///
/// Mirrors the server's `crypto::stream_session`:
///   - ephemeral X25519 key agreement,
///   - HKDF-SHA256 into two direction-separated AES-256-GCM keys,
///   - strictly-monotonic 96-bit counter nonces (`0000_0000 || counter_be`),
///     which prevent nonce reuse and reject replayed / reordered frames.
///
/// The derived keys and counters are per-connection; a new handshake must run
/// for every WebSocket connection.
enum ChatStreamCrypto {
    /// HKDF `info` strings — must match the server byte-for-byte.
    static let clientToServerInfo = Data("encryptr chat-stream v1 c2s".utf8)
    static let serverToClientInfo = Data("encryptr chat-stream v1 s2c".utf8)
    /// AES-GCM additional authenticated data, per direction.
    static let clientToServerAAD = Data("c2s".utf8)
    static let serverToClientAAD = Data("s2c".utf8)
    static let nonceLength = 12
    static let tagLength = 16
    static let publicKeyLength = 32

    /// 96-bit nonce: four zero bytes then the big-endian counter.
    static func counterNonce(_ counter: UInt64) -> Data {
        var nonce = Data(count: nonceLength)
        let bigEndian = counter.bigEndian
        withUnsafeBytes(of: bigEndian) { raw in
            nonce.replaceSubrange(4..<nonceLength, with: raw)
        }
        return nonce
    }
}

enum ChatStreamCryptoError: LocalizedError {
    case invalidServerKey
    case shortCiphertext
    case unexpectedNonce
    case decryptionFailed

    var errorDescription: String? {
        switch self {
        case .invalidServerKey: return "The server sent an invalid handshake key."
        case .shortCiphertext: return "A stream frame was truncated."
        case .unexpectedNonce: return "A stream frame arrived out of order (possible replay)."
        case .decryptionFailed: return "A stream frame failed authentication."
        }
    }
}

/// One established client stream session. Drive it from a single task —
/// the counters are mutated in place and are not synchronised.
final class ClientStreamSession {
    private let sendKey: SymmetricKey // client → server (c2s)
    private let recvKey: SymmetricKey // server → client (s2c)
    private var sendCounter: UInt64 = 0
    private var recvCounter: UInt64 = 0

    /// Raw 32-byte X25519 public key to send in `client_hello`.
    let clientPublicKey: Data

    /// Runs the client side of the handshake against the server's ephemeral
    /// public key (32 raw X25519 bytes from `server_hello`).
    init(serverPublicKey: Data) throws {
        guard serverPublicKey.count == ChatStreamCrypto.publicKeyLength else {
            throw ChatStreamCryptoError.invalidServerKey
        }
        let privateKey = Curve25519.KeyAgreement.PrivateKey()
        let publicKey = privateKey.publicKey.rawRepresentation

        let serverKey: Curve25519.KeyAgreement.PublicKey
        do {
            serverKey = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: serverPublicKey)
        } catch {
            throw ChatStreamCryptoError.invalidServerKey
        }
        let shared = try privateKey.sharedSecretFromKeyAgreement(with: serverKey)

        // Salt binds the derived keys to this handshake transcript. Order must
        // match the server: server public key, then client public key.
        var salt = Data()
        salt.append(serverPublicKey)
        salt.append(publicKey)

        self.sendKey = shared.hkdfDerivedSymmetricKey(
            using: SHA256.self, salt: salt,
            sharedInfo: ChatStreamCrypto.clientToServerInfo, outputByteCount: 32
        )
        self.recvKey = shared.hkdfDerivedSymmetricKey(
            using: SHA256.self, salt: salt,
            sharedInfo: ChatStreamCrypto.serverToClientInfo, outputByteCount: 32
        )
        self.clientPublicKey = publicKey
    }

    /// Encrypts a client→server payload. Returns `(ciphertext‖tag, nonce)`,
    /// matching the wire layout the server's aead expects.
    func seal(_ plaintext: Data) throws -> (ciphertext: Data, nonce: Data) {
        let nonceData = ChatStreamCrypto.counterNonce(sendCounter)
        let nonce = try AES.GCM.Nonce(data: nonceData)
        let box = try AES.GCM.seal(
            plaintext, using: sendKey, nonce: nonce,
            authenticating: ChatStreamCrypto.clientToServerAAD
        )
        sendCounter &+= 1
        return (box.ciphertext + box.tag, nonceData)
    }

    /// Decrypts a server→client frame, enforcing the next expected counter so
    /// replayed or reordered frames are rejected before authentication.
    func open(ciphertext: Data, nonce: Data) throws -> Data {
        guard nonce == ChatStreamCrypto.counterNonce(recvCounter) else {
            throw ChatStreamCryptoError.unexpectedNonce
        }
        guard ciphertext.count >= ChatStreamCrypto.tagLength else {
            throw ChatStreamCryptoError.shortCiphertext
        }
        let tag = ciphertext.suffix(ChatStreamCrypto.tagLength)
        let body = ciphertext.prefix(ciphertext.count - ChatStreamCrypto.tagLength)
        do {
            let box = try AES.GCM.SealedBox(
                nonce: AES.GCM.Nonce(data: nonce),
                ciphertext: body,
                tag: tag
            )
            let plaintext = try AES.GCM.open(
                box, using: recvKey,
                authenticating: ChatStreamCrypto.serverToClientAAD
            )
            recvCounter &+= 1
            return plaintext
        } catch {
            throw ChatStreamCryptoError.decryptionFailed
        }
    }
}
