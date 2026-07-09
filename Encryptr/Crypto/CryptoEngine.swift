import CryptoKit
import Foundation

/// Symmetric encryption boundary. One implementation (AES-256-GCM via
/// CryptoKit); the protocol exists so tests can assert against the interface
/// and future algorithms can slot in behind it.
protocol CryptoEngine: Sendable {
    func seal(_ plaintext: Data, with key: SymmetricKey) throws -> Data
    func open(_ combined: Data, with key: SymmetricKey) throws -> Data
    func makeKey() -> SymmetricKey
}

enum CryptoEngineError: LocalizedError {
    case sealFailed
    case malformedCiphertext

    var errorDescription: String? {
        switch self {
        case .sealFailed: return "Encryption failed."
        case .malformedCiphertext: return "Stored ciphertext is corrupted or was produced by a different key."
        }
    }
}

struct AESGCMEngine: CryptoEngine {
    func seal(_ plaintext: Data, with key: SymmetricKey) throws -> Data {
        let box = try AES.GCM.seal(plaintext, using: key)
        guard let combined = box.combined else { throw CryptoEngineError.sealFailed }
        return combined
    }

    func open(_ combined: Data, with key: SymmetricKey) throws -> Data {
        do {
            let box = try AES.GCM.SealedBox(combined: combined)
            return try AES.GCM.open(box, using: key)
        } catch {
            // Collapse CryptoKit's error zoo into one domain error; callers
            // treat any failure as "wrong key or corrupted data".
            throw CryptoEngineError.malformedCiphertext
        }
    }

    func makeKey() -> SymmetricKey {
        SymmetricKey(size: .bits256)
    }
}

extension CryptoEngine {
    func sealString(_ text: String, with key: SymmetricKey) throws -> Data {
        try seal(Data(text.utf8), with: key)
    }

    func openString(_ combined: Data, with key: SymmetricKey) throws -> String {
        let data = try open(combined, with: key)
        guard let text = String(data: data, encoding: .utf8) else {
            throw CryptoEngineError.malformedCiphertext
        }
        return text
    }
}

extension SymmetricKey {
    var rawData: Data {
        withUnsafeBytes { Data($0) }
    }
}
