import Foundation

// MARK: - Wire DTOs
//
// These mirror the backend contract (docs/openapi.yaml on the server).
// `APIClient` bridges snake_case ↔ camelCase and RFC 3339 dates, so the Swift
// types keep camelCase naming.

struct RemoteConversation: Decodable, Sendable, Equatable {
    let id: UUID
    let ciphertext: String?
    let nonce: String?
    let algorithm: String?
    let keyID: UUID?
    let model: String?
    let createdAt: Date
    let updatedAt: Date
}

struct CreateConversationRequest: Encodable, Sendable {
    let ciphertext: String?
    let nonce: String?
    let algorithm: String?
    let keyID: UUID?
    let model: String?
}

struct UpdateConversationRequest: Encodable, Sendable {
    let ciphertext: String?
    let nonce: String?
    let algorithm: String?
    let keyID: UUID?
    let model: String?
}

struct RemoteMessage: Decodable, Sendable, Equatable {
    let id: UUID
    let conversationID: UUID
    let role: String
    let ciphertext: String
    let nonce: String
    let algorithm: String
    let keyID: UUID?
    let createdAt: Date
}

struct CreateMessageRequest: Encodable, Sendable {
    let conversationID: UUID
    let role: String
    let ciphertext: String
    let nonce: String
    let algorithm: String?
    let keyID: UUID?
}

struct RemoteKey: Decodable, Sendable, Equatable {
    let id: UUID
    let ed25519PublicKey: String
    let x25519PublicKey: String
    let label: String
    let createdAt: Date
}

struct CreateKeyRequest: Encodable, Sendable {
    let ed25519PublicKey: String
    let x25519PublicKey: String
    let label: String?
}

// MARK: - Payload ↔ wire mapping

/// Bridges the in-app `EncryptedPayload` (a CryptoKit AES-GCM combined box:
/// `nonce ‖ ciphertext ‖ tag`) and the server's split representation
/// (base64 `ciphertext = ciphertext‖tag` plus base64 `nonce`).
enum MessageWire {
    static let algorithm = "AES-256-GCM"

    enum WireError: LocalizedError {
        case malformed
        var errorDescription: String? { "A stored message payload could not be decoded." }
    }

    /// Splits a combined sealed box into the base64 `(ciphertext, nonce)` pair
    /// the server stores.
    static func split(_ payload: EncryptedPayload) throws -> (ciphertext: String, nonce: String) {
        let combined = payload.combined
        guard combined.count >= ChatStreamCrypto.nonceLength + ChatStreamCrypto.tagLength else {
            throw WireError.malformed
        }
        let nonce = combined.prefix(ChatStreamCrypto.nonceLength)
        let ciphertext = combined.dropFirst(ChatStreamCrypto.nonceLength)
        return (Data(ciphertext).base64EncodedString(), Data(nonce).base64EncodedString())
    }

    /// Reassembles a combined sealed box from the server's split fields.
    static func combined(ciphertext: String, nonce: String) throws -> Data {
        guard let ciphertextData = Data(base64Encoded: ciphertext),
              let nonceData = Data(base64Encoded: nonce),
              nonceData.count == ChatStreamCrypto.nonceLength,
              ciphertextData.count >= ChatStreamCrypto.tagLength else {
            throw WireError.malformed
        }
        return nonceData + ciphertextData
    }
}

// MARK: - Client

/// Typed client for the backend's conversation / message / key-directory
/// endpoints. Every call flows through the authenticated `APIClient`.
struct RemoteSyncService: Sendable {
    private let api: APIClient

    init(api: APIClient) {
        self.api = api
    }

    // Conversations

    func listConversations() async throws -> [RemoteConversation] {
        try await api.get("/conversations")
    }

    func createConversation(titlePayload: EncryptedPayload?, model: String?) async throws -> RemoteConversation {
        let split = try titlePayload.map(MessageWire.split)
        return try await api.post("/conversations", body: CreateConversationRequest(
            ciphertext: split?.ciphertext,
            nonce: split?.nonce,
            algorithm: titlePayload == nil ? nil : MessageWire.algorithm,
            keyID: titlePayload?.keyID,
            model: model
        ))
    }

    func updateConversation(id: UUID, titlePayload: EncryptedPayload?, model: String?) async throws -> RemoteConversation {
        let split = try titlePayload.map(MessageWire.split)
        return try await api.put("/conversations/\(id.uuidString)", body: UpdateConversationRequest(
            ciphertext: split?.ciphertext,
            nonce: split?.nonce,
            algorithm: titlePayload == nil ? nil : MessageWire.algorithm,
            keyID: titlePayload?.keyID,
            model: model
        ))
    }

    func deleteConversation(id: UUID) async throws {
        try await api.delete("/conversations/\(id.uuidString)")
    }

    // Messages

    func listMessages(conversationID: UUID, limit: Int? = nil, before: UUID? = nil) async throws -> [RemoteMessage] {
        var query = "conversation_id=\(conversationID.uuidString)"
        if let limit { query += "&limit=\(limit)" }
        if let before { query += "&before=\(before.uuidString)" }
        return try await api.get("/messages?\(query)")
    }

    /// Uploads one encrypted message. The plaintext never leaves the device;
    /// only the sealed payload is transmitted.
    func createMessage(
        conversationID: UUID,
        role: MessageRole,
        payload: EncryptedPayload
    ) async throws -> RemoteMessage {
        let split = try MessageWire.split(payload)
        return try await api.post("/messages", body: CreateMessageRequest(
            conversationID: conversationID,
            role: role.rawValue,
            ciphertext: split.ciphertext,
            nonce: split.nonce,
            algorithm: MessageWire.algorithm,
            keyID: payload.keyID
        ))
    }

    func deleteMessage(id: UUID) async throws {
        try await api.delete("/messages/\(id.uuidString)")
    }

    // Key directory

    func listKeys() async throws -> [RemoteKey] {
        try await api.get("/keys")
    }

    /// Publishes this device's public identity keys. Idempotent server-side —
    /// a duplicate returns 409, which callers may treat as success.
    @discardableResult
    func publishKeys(_ keys: IdentityPublicKeys, label: String? = nil) async throws -> RemoteKey {
        try await api.post("/keys", body: CreateKeyRequest(
            ed25519PublicKey: keys.signingPublicKey.base64EncodedString(),
            x25519PublicKey: keys.agreementPublicKey.base64EncodedString(),
            label: label
        ))
    }
}
