import Foundation

/// Conversation lifecycle operations. Thin by design: orchestration and
/// policy live here, mechanics live in repositories.
struct ConversationUseCases: Sendable {
    private let conversations: any ConversationRepository
    private let messages: any MessageRepository

    init(conversations: any ConversationRepository, messages: any MessageRepository) {
        self.conversations = conversations
        self.messages = messages
    }

    func list(includeArchived: Bool = false) async throws -> [Conversation] {
        try await conversations.conversations(includeArchived: includeArchived)
            .sorted { lhs, rhs in
                // Pinned first, then most recently updated.
                if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
                return lhs.updatedAt > rhs.updatedAt
            }
    }

    func create(providerID: String, modelID: String) async throws -> Conversation {
        try await conversations.create(
            title: String(localized: "New Chat"),
            providerID: providerID,
            modelID: modelID
        )
    }

    func rename(id: UUID, title: String) async throws {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try await conversations.rename(id: id, title: trimmed)
    }

    func togglePin(_ conversation: Conversation) async throws {
        try await conversations.setPinned(id: conversation.id, pinned: !conversation.isPinned)
    }

    func setArchived(id: UUID, archived: Bool) async throws {
        try await conversations.setArchived(id: id, archived: archived)
    }

    /// Deletes the conversation, its messages, and its encryption key.
    func delete(id: UUID) async throws {
        try await messages.deleteAll(in: id)
        try await conversations.delete(id: id)
    }

    func search(query: String) async throws -> [Conversation] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return try await list() }
        return try await conversations.search(query: trimmed)
    }
}
