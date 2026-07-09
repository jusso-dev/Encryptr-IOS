import Foundation
import Testing
@testable import Encryptr

@Suite("SSE line parser")
struct SSEParserTests {
    @Test("extracts payload after data: prefix")
    func extractsPayload() {
        #expect(SSEParser.payload(fromLine: "data: {\"delta\":\"hi\"}") == "{\"delta\":\"hi\"}")
    }

    @Test("tolerates missing space after colon")
    func noSpace() {
        #expect(SSEParser.payload(fromLine: "data:{\"x\":1}") == "{\"x\":1}")
    }

    @Test("ignores non-data lines", arguments: [
        ": keep-alive comment",
        "event: message",
        "",
        "id: 42",
    ])
    func ignoresNonData(line: String) {
        #expect(SSEParser.payload(fromLine: line) == nil)
    }

    @Test("blank data payload returns nil")
    func blankPayload() {
        #expect(SSEParser.payload(fromLine: "data:   ") == nil)
    }

    @Test("recognises the stream terminator token")
    func terminator() {
        #expect(SSEParser.payload(fromLine: "data: [DONE]") == SSEParser.terminator)
    }
}

@Suite("Encrypted payload encoding")
struct EncryptedPayloadTests {
    @Test("Codable round-trips combined bytes and key id")
    func codableRoundTrip() throws {
        let payload = EncryptedPayload(combined: Data([0x01, 0x02, 0x03]), keyID: UUID())
        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode(EncryptedPayload.self, from: data)
        #expect(decoded == payload)
    }
}
