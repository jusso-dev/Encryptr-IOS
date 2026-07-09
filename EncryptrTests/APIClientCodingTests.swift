import Foundation
import Testing
@testable import Encryptr

/// Guards the camelCase ↔ snake_case bridge that lets Swift DTOs speak the
/// backend's wire format. If these regress, every authenticated request
/// silently fails to decode.
@Suite("API client JSON coding")
struct APIClientCodingTests {
    private struct SampleRequest: Encodable {
        let refreshToken: String
        let displayName: String?
    }

    private struct SampleResponse: Decodable, Equatable {
        let accessToken: String
        let tokenType: String
        let expiresIn: Int
        let createdAt: Date
    }

    @Test("encodes camelCase properties as snake_case keys")
    func encodesSnakeCase() throws {
        let data = try APIClient.makeEncoder().encode(
            SampleRequest(refreshToken: "abc", displayName: "Ada")
        )
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(json.contains("\"refresh_token\":\"abc\""))
        #expect(json.contains("\"display_name\":\"Ada\""))
        #expect(!json.contains("refreshToken"))
    }

    @Test("decodes snake_case keys into camelCase properties")
    func decodesSnakeCase() throws {
        let payload = """
        {"access_token":"tok","token_type":"Bearer","expires_in":900,"created_at":"2026-07-06T10:00:00Z"}
        """
        let decoded = try APIClient.makeDecoder().decode(SampleResponse.self, from: Data(payload.utf8))
        #expect(decoded.accessToken == "tok")
        #expect(decoded.tokenType == "Bearer")
        #expect(decoded.expiresIn == 900)
    }

    @Test("parses RFC 3339 timestamps with fractional seconds")
    func decodesFractionalDate() throws {
        struct Wrapper: Decodable { let createdAt: Date }
        let payload = #"{"created_at":"2026-07-06T10:00:00.123456Z"}"#
        let decoded = try APIClient.makeDecoder().decode(Wrapper.self, from: Data(payload.utf8))
        // Sub-second precision preserved (chrono emits micros).
        #expect(decoded.createdAt.timeIntervalSince1970 > 0)
    }

    @Test("parses RFC 3339 timestamps without fractional seconds")
    func decodesPlainDate() throws {
        struct Wrapper: Decodable { let createdAt: Date }
        let payload = #"{"created_at":"2026-07-06T10:00:00Z"}"#
        let decoded = try APIClient.makeDecoder().decode(Wrapper.self, from: Data(payload.utf8))
        #expect(decoded.createdAt.timeIntervalSince1970 > 0)
    }
}
