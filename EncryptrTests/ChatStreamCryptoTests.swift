import CryptoKit
import Foundation
import Testing
@testable import Encryptr

/// Reimplements the *server* half of the stream handshake exactly as the Rust
/// `crypto::stream_session` does, so the tests prove the Swift client
/// interoperates byte-for-byte rather than merely round-tripping with itself.
private struct MirrorServerSession {
    let recvKey: SymmetricKey // client → server (c2s)
    let sendKey: SymmetricKey // server → client (s2c)
    var recvCounter: UInt64 = 0
    var sendCounter: UInt64 = 0

    init(serverPrivate: Curve25519.KeyAgreement.PrivateKey, clientPublic: Data) throws {
        let clientKey = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: clientPublic)
        let shared = try serverPrivate.sharedSecretFromKeyAgreement(with: clientKey)

        // Server salt: its own public key, then the client's.
        var salt = Data()
        salt.append(serverPrivate.publicKey.rawRepresentation)
        salt.append(clientPublic)

        recvKey = shared.hkdfDerivedSymmetricKey(
            using: SHA256.self, salt: salt,
            sharedInfo: ChatStreamCrypto.clientToServerInfo, outputByteCount: 32
        )
        sendKey = shared.hkdfDerivedSymmetricKey(
            using: SHA256.self, salt: salt,
            sharedInfo: ChatStreamCrypto.serverToClientInfo, outputByteCount: 32
        )
    }

    mutating func openClientToServer(ciphertext: Data, nonce: Data) throws -> Data {
        #expect(nonce == ChatStreamCrypto.counterNonce(recvCounter))
        let tag = ciphertext.suffix(ChatStreamCrypto.tagLength)
        let body = ciphertext.prefix(ciphertext.count - ChatStreamCrypto.tagLength)
        let box = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: nonce), ciphertext: body, tag: tag)
        let plaintext = try AES.GCM.open(box, using: recvKey, authenticating: ChatStreamCrypto.clientToServerAAD)
        recvCounter += 1
        return plaintext
    }

    mutating func sealServerToClient(_ plaintext: Data) throws -> (ciphertext: Data, nonce: Data) {
        let nonceData = ChatStreamCrypto.counterNonce(sendCounter)
        let box = try AES.GCM.seal(
            plaintext, using: sendKey,
            nonce: AES.GCM.Nonce(data: nonceData),
            authenticating: ChatStreamCrypto.serverToClientAAD
        )
        sendCounter += 1
        return (box.ciphertext + box.tag, nonceData)
    }
}

@Suite("Chat stream transport crypto")
struct ChatStreamCryptoTests {
    private func establish() throws -> (ClientStreamSession, MirrorServerSession) {
        let serverPrivate = Curve25519.KeyAgreement.PrivateKey()
        let client = try ClientStreamSession(serverPublicKey: serverPrivate.publicKey.rawRepresentation)
        let server = try MirrorServerSession(serverPrivate: serverPrivate, clientPublic: client.clientPublicKey)
        return (client, server)
    }

    @Test("client-sealed prompt decrypts on the server")
    func clientToServer() throws {
        let (client, serverConst) = try establish()
        var server = serverConst
        let prompt = Data("{\"messages\":[]}".utf8)

        let (ciphertext, nonce) = try client.seal(prompt)
        #expect(try server.openClientToServer(ciphertext: ciphertext, nonce: nonce) == prompt)
    }

    @Test("server-sealed chunk decrypts on the client")
    func serverToClient() throws {
        let (client, serverConst) = try establish()
        var server = serverConst

        let (ciphertext, nonce) = try server.sealServerToClient(Data("token".utf8))
        #expect(try client.open(ciphertext: ciphertext, nonce: nonce) == Data("token".utf8))
    }

    @Test("counters advance so a sequence of chunks round-trips in order")
    func orderedSequence() throws {
        let (client, serverConst) = try establish()
        var server = serverConst
        for index in 0..<8 {
            let expected = Data("chunk \(index)".utf8)
            let (ciphertext, nonce) = try server.sealServerToClient(expected)
            #expect(try client.open(ciphertext: ciphertext, nonce: nonce) == expected)
        }
    }

    @Test("a replayed / out-of-order frame is rejected")
    func replayRejected() throws {
        let (client, serverConst) = try establish()
        var server = serverConst
        let (ciphertext, nonce) = try server.sealServerToClient(Data("first".utf8))
        _ = try client.open(ciphertext: ciphertext, nonce: nonce)

        // Same frame again: the client's recv counter has moved on.
        #expect(throws: ChatStreamCryptoError.self) {
            _ = try client.open(ciphertext: ciphertext, nonce: nonce)
        }
    }

    @Test("counter nonce is four zero bytes then a big-endian counter")
    func nonceLayout() {
        #expect(ChatStreamCrypto.counterNonce(0) == Data(repeating: 0, count: 12))
        var expectedOne = Data(repeating: 0, count: 12)
        expectedOne[11] = 1
        #expect(ChatStreamCrypto.counterNonce(1) == expectedOne)
        #expect(ChatStreamCrypto.counterNonce(0).count == ChatStreamCrypto.nonceLength)
    }

    @Test("an invalid server public key is rejected")
    func invalidServerKey() {
        #expect(throws: ChatStreamCryptoError.self) {
            _ = try ClientStreamSession(serverPublicKey: Data([0x00, 0x01, 0x02]))
        }
    }
}
