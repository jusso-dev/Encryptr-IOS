import Foundation

/// Auth against the Encryptr backend, plus fully-local anonymous accounts.
/// Account metadata and JWTs both live in the Keychain — nothing about the
/// user's identity is written to UserDefaults or the database.
actor AuthService: AuthRepository {
    private enum Keys {
        static let account = "auth.account"
    }

    // Wire shapes mirror the backend contract (see docs/openapi.yaml on the
    // server). `APIClient` bridges snake_case ↔ camelCase, so these stay in
    // Swift naming.

    private struct RegisterRequest: Encodable {
        let email: String
        let password: String
        let displayName: String?
    }

    private struct RegisterResponse: Decodable {
        let id: UUID
        let email: String
    }

    private struct LoginRequest: Encodable {
        let email: String
        let password: String
    }

    /// `POST /login` and `/refresh` both return this. It carries no user id,
    /// so identity is fetched separately from `GET /me`.
    private struct TokenResponse: Decodable {
        let accessToken: String
        let refreshToken: String
        let tokenType: String
        let expiresIn: TimeInterval
    }

    private struct MeResponse: Decodable {
        let id: UUID
        let email: String
        let displayName: String?
    }

    private let api: APIClient
    private let tokens: TokenStore
    private let secrets: any SecretStore
    private let identity: IdentityKeyManager
    private let remoteSync: RemoteSyncService

    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(
        api: APIClient,
        tokens: TokenStore,
        secrets: any SecretStore,
        identity: IdentityKeyManager,
        remoteSync: RemoteSyncService
    ) {
        self.api = api
        self.tokens = tokens
        self.secrets = secrets
        self.identity = identity
        self.remoteSync = remoteSync
    }

    func currentAccount() async -> UserAccount? {
        guard let data = try? secrets.data(for: Keys.account) else { return nil }
        return try? decoder.decode(UserAccount.self, from: data)
    }

    /// `POST /register` only creates the account (returns id + email); the
    /// backend issues no tokens there, so we log in immediately afterwards.
    func signUp(email: String, password: String) async throws -> UserAccount {
        let _: RegisterResponse = try await api.post(
            "/register",
            body: RegisterRequest(email: email, password: password, displayName: nil)
        )
        return try await login(email: email, password: password)
    }

    func signIn(email: String, password: String) async throws -> UserAccount {
        try await login(email: email, password: password)
    }

    /// Local-only: no server round trip, no tokens. Conversations stay on
    /// device until the user upgrades to a registered account.
    func signInAnonymously() async throws -> UserAccount {
        let account = UserAccount(id: UUID(), kind: .anonymous, email: nil, createdAt: .now)
        try secrets.set(try encoder.encode(account), for: Keys.account)
        try identity.ensureIdentity()
        return account
    }

    func signOut() async throws {
        // `POST /logout` revokes the refresh token server-side; best-effort,
        // since local sign-out must succeed even if the network is down.
        if let account = await currentAccount(), account.kind == .registered {
            try? await api.post("/logout")
        }
        try await tokens.clear()
        try secrets.removeData(for: Keys.account)
    }

    /// The backend exposes no account-deletion endpoint yet, so this wipes
    /// the local session and key material only. Revisit when the server adds
    /// `DELETE /me` (or similar).
    func deleteAccount() async throws {
        try await signOut()
    }

    /// Logs in, persists the token pair, then resolves the account identity
    /// from `GET /me` (the token response carries no user id).
    private func login(email: String, password: String) async throws -> UserAccount {
        let token: TokenResponse = try await api.post(
            "/login",
            body: LoginRequest(email: email, password: password)
        )
        try await tokens.store(
            AuthTokens(
                accessToken: token.accessToken,
                refreshToken: token.refreshToken,
                expiresAt: Date.now.addingTimeInterval(token.expiresIn)
            )
        )

        // Now authenticated: fetch canonical identity.
        let me: MeResponse = try await api.get("/me")
        let account = UserAccount(id: me.id, kind: .registered, email: me.email, createdAt: .now)
        try secrets.set(try encoder.encode(account), for: Keys.account)

        // Publish this device's public keys to the server's key directory.
        // Best-effort: a 409 (already published) or transient failure must not
        // block sign-in.
        let publicKeys = try identity.ensureIdentity()
        _ = try? await remoteSync.publishKeys(publicKeys)
        return account
    }
}
