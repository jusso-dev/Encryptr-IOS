import Foundation

/// Conversation CRUD. Implementations own encryption of content-bearing
/// fields; callers work in plaintext.
protocol ConversationRepository: Sendable {
    func conversations(includeArchived: Bool) async throws -> [Conversation]
    func conversation(id: UUID) async throws -> Conversation?
    func create(title: String, providerID: String, modelID: String) async throws -> Conversation
    func rename(id: UUID, title: String) async throws
    func setPinned(id: UUID, pinned: Bool) async throws
    func setArchived(id: UUID, archived: Bool) async throws
    func setModel(id: UUID, providerID: String, modelID: String) async throws
    func delete(id: UUID) async throws
    func search(query: String) async throws -> [Conversation]
}
