import Foundation
import Testing
@testable import Encryptr

@Suite("Chat stream frame codec")
struct ChatStreamFramesTests {
    private func json(_ frame: ClientFrame) throws -> String {
        let data = try JSONEncoder().encode(frame)
        return try #require(String(data: data, encoding: .utf8))
    }

    @Test("client_hello encodes with a snake_case type tag and public_key")
    func encodesClientHello() throws {
        let text = try json(.clientHello(publicKey: "AAAA"))
        #expect(text.contains("\"type\":\"client_hello\""))
        #expect(text.contains("\"public_key\":\"AAAA\""))
    }

    @Test("prompt encodes ciphertext and nonce")
    func encodesPrompt() throws {
        let text = try json(.prompt(ciphertext: "CT", nonce: "NC"))
        #expect(text.contains("\"type\":\"prompt\""))
        #expect(text.contains("\"ciphertext\":\"CT\""))
        #expect(text.contains("\"nonce\":\"NC\""))
    }

    @Test("close encodes to just the type tag")
    func encodesClose() throws {
        #expect(try json(.close) == "{\"type\":\"close\"}")
    }

    @Test("decodes each server frame variant")
    func decodesServerFrames() throws {
        let decoder = JSONDecoder()
        func decode(_ raw: String) throws -> ServerFrame {
            try decoder.decode(ServerFrame.self, from: Data(raw.utf8))
        }
        #expect(try decode(#"{"type":"server_hello","public_key":"PK"}"#) == .serverHello(publicKey: "PK"))
        #expect(try decode(#"{"type":"chunk","ciphertext":"C","nonce":"N"}"#) == .chunk(ciphertext: "C", nonce: "N"))
        #expect(try decode(#"{"type":"done"}"#) == .done)
        #expect(try decode(#"{"type":"error","code":"rate_limited","message":"slow down"}"#)
            == .error(code: "rate_limited", message: "slow down"))
    }

    @Test("an unknown frame type is a decoding error")
    func rejectsUnknownType() {
        #expect(throws: (any Error).self) {
            _ = try JSONDecoder().decode(ServerFrame.self, from: Data(#"{"type":"mystery"}"#.utf8))
        }
    }
}

@Suite("Encrypted message wire mapping")
struct MessageWireTests {
    /// combined = nonce(12) ‖ ciphertext ‖ tag(16)
    private func samplePayload() -> EncryptedPayload {
        var combined = Data()
        combined.append(Data(repeating: 0xAA, count: 12)) // nonce
        combined.append(Data(repeating: 0xBB, count: 20)) // ciphertext body
        combined.append(Data(repeating: 0xCC, count: 16)) // tag
        return EncryptedPayload(combined: combined, keyID: UUID())
    }

    @Test("split then combine reconstructs the original sealed box")
    func roundTrip() throws {
        let payload = samplePayload()
        let split = try MessageWire.split(payload)
        let rebuilt = try MessageWire.combined(ciphertext: split.ciphertext, nonce: split.nonce)
        #expect(rebuilt == payload.combined)
    }

    @Test("split isolates the 12-byte nonce from ciphertext‖tag")
    func splitsNonce() throws {
        let payload = samplePayload()
        let split = try MessageWire.split(payload)
        let nonce = Data(base64Encoded: split.nonce)
        let ciphertext = Data(base64Encoded: split.ciphertext)
        #expect(nonce == Data(repeating: 0xAA, count: 12))
        #expect(ciphertext?.count == 36) // 20 body + 16 tag
    }

    @Test("a too-short payload is rejected")
    func rejectsShort() {
        let payload = EncryptedPayload(combined: Data(repeating: 0, count: 10), keyID: UUID())
        #expect(throws: (any Error).self) {
            _ = try MessageWire.split(payload)
        }
    }

    @Test("malformed base64 fails to combine")
    func rejectsMalformed() {
        #expect(throws: (any Error).self) {
            _ = try MessageWire.combined(ciphertext: "!!!not-base64!!!", nonce: "AAAA")
        }
    }
}
