import Foundation

/// Errors surfaced by the HTTP layer.
enum APIError: LocalizedError, Equatable {
    case invalidURL
    case unauthorized
    case httpError(status: Int, body: String)
    case decodingFailed
    case offline

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid server URL. Check Settings → Developer."
        case .unauthorized: return "Session expired. Sign in again."
        case .httpError(let status, _): return "Server error (HTTP \(status))."
        case .decodingFailed: return "Unexpected server response."
        case .offline: return "You appear to be offline."
        }
    }
}

/// Supplies fresh access tokens to outbound requests, refreshing when
/// expired. Implemented by `TokenStore`.
protocol AccessTokenProviding: Sendable {
    func validAccessToken() async throws -> String?
}

/// Thin async HTTP client. All Encryptr-backend traffic flows through here,
/// picking up auth headers and certificate pinning from the shared session.
struct APIClient: Sendable {
    let baseURL: URL
    private let session: URLSession
    private let tokens: (any AccessTokenProviding)?
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(baseURL: URL, session: URLSession, tokens: (any AccessTokenProviding)? = nil) {
        self.baseURL = baseURL
        self.session = session
        self.tokens = tokens
        self.encoder = APIClient.makeEncoder()
        self.decoder = APIClient.makeDecoder()
    }

    /// The Encryptr backend speaks snake_case JSON with RFC 3339 timestamps,
    /// so Swift's camelCase DTOs are bridged here rather than by hand-written
    /// `CodingKeys` on every type.
    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        // chrono serialises timestamps with fractional seconds; the plain
        // `.iso8601` strategy rejects those, so parse leniently.
        decoder.dateDecodingStrategy = .custom { decoder in
            let raw = try decoder.singleValueContainer().decode(String.self)
            if let date = ISO8601DateFormatter.fractional.date(from: raw)
                ?? ISO8601DateFormatter.plain.date(from: raw) {
                return date
            }
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Invalid RFC 3339 date: \(raw)")
            )
        }
        return decoder
    }

    func get<Response: Decodable>(_ path: String) async throws -> Response {
        try await send(path: path, method: "GET", body: Optional<Int>.none)
    }

    func post<Body: Encodable, Response: Decodable>(_ path: String, body: Body) async throws -> Response {
        try await send(path: path, method: "POST", body: body)
    }

    func put<Body: Encodable, Response: Decodable>(_ path: String, body: Body) async throws -> Response {
        try await send(path: path, method: "PUT", body: body)
    }

    /// POST with a request body where the server replies `204 No Content`.
    func post(_ path: String, body: some Encodable) async throws {
        let _: EmptyResponse = try await send(path: path, method: "POST", body: body)
    }

    /// POST with neither a request nor a response body (e.g. logout).
    func post(_ path: String) async throws {
        let _: EmptyResponse = try await send(path: path, method: "POST", body: Optional<Int>.none)
    }

    func delete(_ path: String) async throws {
        let _: EmptyResponse = try await send(path: path, method: "DELETE", body: Optional<Int>.none)
    }

    private func send<Body: Encodable, Response: Decodable>(
        path: String,
        method: String,
        body: Body?
    ) async throws -> Response {
        guard let url = URL(string: path, relativeTo: baseURL) else {
            throw APIError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let body {
            request.httpBody = try encoder.encode(body)
        }
        if let token = try await tokens?.validAccessToken() {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .notConnectedToInternet {
            throw APIError.offline
        }

        guard let http = response as? HTTPURLResponse else { throw APIError.decodingFailed }
        switch http.statusCode {
        case 200..<300:
            break
        case 401:
            throw APIError.unauthorized
        default:
            throw APIError.httpError(
                status: http.statusCode,
                body: String(data: data.prefix(512), encoding: .utf8) ?? ""
            )
        }

        // `204 No Content` (and any empty-body success) carries nothing to
        // decode; callers that expect `EmptyResponse` get one for free.
        if data.isEmpty, let empty = EmptyResponse() as? Response {
            return empty
        }

        do {
            return try decoder.decode(Response.self, from: data)
        } catch {
            throw APIError.decodingFailed
        }
    }
}

struct EmptyResponse: Decodable {
    init() {}
    init(from decoder: any Decoder) throws {}
}

private extension ISO8601DateFormatter {
    // `ISO8601DateFormatter` is documented thread-safe for parsing, and these
    // instances are configured once and only read — safe to share.
    nonisolated(unsafe) static let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    nonisolated(unsafe) static let plain: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()
}
