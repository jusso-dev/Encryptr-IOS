import Foundation

enum MessageRole: String, Codable, Sendable {
    case user
    case assistant
    case system
}

enum MessageStatus: String, Codable, Sendable {
    /// Persisted locally, not yet acknowledged by the backend.
    case pending
    /// Waiting in the offline queue for connectivity.
    case queued
    /// Currently receiving streamed tokens.
    case streaming
    case sent
    case failed
}

/// A single chat message. `content` is plaintext only in memory; it is
/// encrypted with the conversation key before it reaches persistence or
/// the network.
struct Message: Identifiable, Hashable, Sendable {
    let id: UUID
    let conversationID: UUID
    var role: MessageRole
    var content: String
    var createdAt: Date
    var status: MessageStatus
    var modelID: String?

    init(
        id: UUID = UUID(),
        conversationID: UUID,
        role: MessageRole,
        content: String,
        createdAt: Date = .now,
        status: MessageStatus = .sent,
        modelID: String? = nil
    ) {
        self.id = id
        self.conversationID = conversationID
        self.role = role
        self.content = content
        self.createdAt = createdAt
        self.status = status
        self.modelID = modelID
    }
}
