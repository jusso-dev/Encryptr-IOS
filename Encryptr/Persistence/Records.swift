import Foundation
import SwiftData

/// SwiftData schema. Content-bearing fields are `Data` blobs of AES-GCM
/// ciphertext — the database never contains plaintext conversation content.
/// Non-sensitive metadata (timestamps, flags, provider IDs) stays queryable.

@Model
final class ConversationRecord {
    @Attribute(.unique) var id: UUID
    var encryptedTitle: Data
    var createdAt: Date
    var updatedAt: Date
    var isPinned: Bool
    var isArchived: Bool
    var providerID: String
    var modelID: String

    @Relationship(deleteRule: .cascade, inverse: \MessageRecord.conversation)
    var messages: [MessageRecord] = []

    @Relationship(deleteRule: .cascade, inverse: \DraftRecord.conversation)
    var draft: DraftRecord?

    init(
        id: UUID,
        encryptedTitle: Data,
        createdAt: Date,
        updatedAt: Date,
        isPinned: Bool,
        isArchived: Bool,
        providerID: String,
        modelID: String
    ) {
        self.id = id
        self.encryptedTitle = encryptedTitle
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isPinned = isPinned
        self.isArchived = isArchived
        self.providerID = providerID
        self.modelID = modelID
    }
}

@Model
final class MessageRecord {
    @Attribute(.unique) var id: UUID
    var conversationID: UUID
    var encryptedContent: Data
    var roleRaw: String
    var statusRaw: String
    var createdAt: Date
    var modelID: String?

    var conversation: ConversationRecord?

    init(
        id: UUID,
        conversationID: UUID,
        encryptedContent: Data,
        roleRaw: String,
        statusRaw: String,
        createdAt: Date,
        modelID: String?
    ) {
        self.id = id
        self.conversationID = conversationID
        self.encryptedContent = encryptedContent
        self.roleRaw = roleRaw
        self.statusRaw = statusRaw
        self.createdAt = createdAt
        self.modelID = modelID
    }
}

@Model
final class DraftRecord {
    @Attribute(.unique) var conversationID: UUID
    var encryptedText: Data
    var updatedAt: Date

    var conversation: ConversationRecord?

    init(conversationID: UUID, encryptedText: Data, updatedAt: Date) {
        self.conversationID = conversationID
        self.encryptedText = encryptedText
        self.updatedAt = updatedAt
    }
}
