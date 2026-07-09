import CryptoKit
import Foundation
import Testing
@testable import Encryptr

@Suite("AES-256-GCM crypto engine")
struct CryptoEngineTests {
    let engine = AESGCMEngine()

    @Test("seal then open round-trips the plaintext")
    func roundTrip() throws {
        let key = engine.makeKey()
        let plaintext = Data("the server never sees this".utf8)

        let sealed = try engine.seal(plaintext, with: key)
        let opened = try engine.open(sealed, with: key)

        #expect(opened == plaintext)
        #expect(sealed != plaintext)
    }

    @Test("ciphertext is non-deterministic across seals")
    func freshNoncePerSeal() throws {
        let key = engine.makeKey()
        let plaintext = Data("repeatable input".utf8)

        let a = try engine.seal(plaintext, with: key)
        let b = try engine.seal(plaintext, with: key)

        // Distinct nonces mean identical plaintext never yields identical ciphertext.
        #expect(a != b)
    }

    @Test("opening with the wrong key fails as corruption")
    func wrongKeyFails() throws {
        let plaintext = Data("secret".utf8)
        let sealed = try engine.seal(plaintext, with: engine.makeKey())

        #expect(throws: CryptoEngineError.self) {
            _ = try engine.open(sealed, with: engine.makeKey())
        }
    }

    @Test("tampered ciphertext is rejected by the GCM tag")
    func tamperingDetected() throws {
        let key = engine.makeKey()
        var sealed = try engine.seal(Data("integrity".utf8), with: key)
        sealed[sealed.count - 1] ^= 0xFF // flip a bit in the tag

        #expect(throws: CryptoEngineError.self) {
            _ = try engine.open(sealed, with: key)
        }
    }

    @Test("string helpers round-trip UTF-8")
    func stringHelpers() throws {
        let key = engine.makeKey()
        let text = "emoji 🔐 and unicode ✓"

        let sealed = try engine.sealString(text, with: key)
        #expect(try engine.openString(sealed, with: key) == text)
    }

    @Test("SymmetricKey.rawData exposes 32 bytes for 256-bit keys")
    func rawDataSize() {
        #expect(engine.makeKey().rawData.count == 32)
    }
}
