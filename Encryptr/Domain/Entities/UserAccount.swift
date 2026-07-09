import Foundation

enum AccountKind: String, Codable, Sendable {
    /// Registered against the Encryptr backend with email/password.
    case registered
    /// Device-local account; no server identity exists.
    case anonymous
}

struct UserAccount: Identifiable, Hashable, Sendable, Codable {
    let id: UUID
    var kind: AccountKind
    var email: String?
    var createdAt: Date
}

/// JWT pair returned by the auth endpoints. Persisted only in the Keychain.
struct AuthTokens: Codable, Sendable, Equatable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date

    var isExpired: Bool {
        // Refresh slightly early so an in-flight request never carries a
        // token that expires mid-request.
        Date.now >= expiresAt.addingTimeInterval(-30)
    }
}
