import Foundation

/// Keychain-backed JWT storage with automatic refresh.
///
/// Actor-isolated so concurrent requests share one in-flight refresh instead
/// of racing to redeem the same refresh token.
actor TokenStore: AccessTokenProviding {
    private enum Keys {
        static let tokens = "auth.tokens"
    }

    private struct RefreshRequest: Encodable {
        let refreshToken: String
    }

    private struct RefreshResponse: Decodable {
        let accessToken: String
        let refreshToken: String
        let expiresIn: TimeInterval
    }

    private let secrets: any SecretStore
    /// Unauthenticated client — refresh must not recurse into token lookup.
    private let refreshClient: APIClient
    private var inFlightRefresh: Task<AuthTokens, Error>?

    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(secrets: any SecretStore, refreshClient: APIClient) {
        self.secrets = secrets
        self.refreshClient = refreshClient
    }

    func store(_ tokens: AuthTokens) throws {
        try secrets.set(try encoder.encode(tokens), for: Keys.tokens)
    }

    func clear() throws {
        try secrets.removeData(for: Keys.tokens)
    }

    func currentTokens() throws -> AuthTokens? {
        guard let data = try secrets.data(for: Keys.tokens) else { return nil }
        return try decoder.decode(AuthTokens.self, from: data)
    }

    /// Returns a non-expired access token, refreshing if needed.
    /// Returns nil when signed out (anonymous accounts have no tokens).
    func validAccessToken() async throws -> String? {
        guard let tokens = try currentTokens() else { return nil }
        guard tokens.isExpired else { return tokens.accessToken }

        if let refresh = inFlightRefresh {
            return try await refresh.value.accessToken
        }

        let refresh = Task<AuthTokens, Error> { [refreshClient] in
            let response: RefreshResponse = try await refreshClient.post(
                "/refresh",
                body: RefreshRequest(refreshToken: tokens.refreshToken)
            )
            return AuthTokens(
                accessToken: response.accessToken,
                refreshToken: response.refreshToken,
                expiresAt: Date.now.addingTimeInterval(response.expiresIn)
            )
        }
        inFlightRefresh = refresh
        defer { inFlightRefresh = nil }

        let fresh = try await refresh.value
        try store(fresh)
        return fresh.accessToken
    }
}
