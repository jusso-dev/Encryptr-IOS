import Foundation

/// A chat conversation. Content-bearing fields (`title`) are decrypted at the
/// repository boundary; the persistence layer only ever sees ciphertext.
struct Conversation: Identifiable, Hashable, Sendable {
    let id: UUID
    var title: String
    var createdAt: Date
    var updatedAt: Date
    var isPinned: Bool
    var isArchived: Bool
    var providerID: String
    var modelID: String

    init(
        id: UUID = UUID(),
        title: String,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        isPinned: Bool = false,
        isArchived: Bool = false,
        providerID: String,
        modelID: String
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isPinned = isPinned
        self.isArchived = isArchived
        self.providerID = providerID
        self.modelID = modelID
    }
}
