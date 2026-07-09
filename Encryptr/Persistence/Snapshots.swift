import Foundation

/// Sendable snapshots of records. `@Model` classes are bound to their
/// ModelContext and cannot cross actor boundaries; these structs carry the
/// (still encrypted) state out of `PersistenceStore`.

struct ConversationSnapshot: Sendable {
    var id: UUID
    var encryptedTitle: Data
    var createdAt: Date
    var updatedAt: Date
    var isPinned: Bool
    var isArchived: Bool
    var providerID: String
    var modelID: String
}

struct MessageSnapshot: Sendable {
    var id: UUID
    var conversationID: UUID
    var encryptedContent: Data
    var roleRaw: String
    var statusRaw: String
    var createdAt: Date
    var modelID: String?
}
