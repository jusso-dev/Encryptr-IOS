import Foundation

/// Encrypting adapter between the domain and SwiftData. Titles are sealed
/// with the conversation's own key; deleting a conversation also destroys
/// that key, making any surviving ciphertext permanently unreadable.
struct SwiftDataConversationRepository: ConversationRepository {
    private let store: PersistenceStore
    private let keys: ConversationKeyStore
    private let engine: any CryptoEngine

    init(store: PersistenceStore, keys: ConversationKeyStore, engine: any CryptoEngine) {
        self.store = store
        self.keys = keys
        self.engine = engine
    }

    func conversations(includeArchived: Bool) async throws -> [Conversation] {
        try await store.conversations(includeArchived: includeArchived)
            .compactMap { try? decrypt($0) }
    }

    func conversation(id: UUID) async throws -> Conversation? {
        guard let snapshot = try await store.conversation(id: id) else { return nil }
        return try decrypt(snapshot)
    }

    func create(title: String, providerID: String, modelID: String) async throws -> Conversation {
        let conversation = Conversation(title: title, providerID: providerID, modelID: modelID)
        let key = try keys.key(for: conversation.id)
        let snapshot = ConversationSnapshot(
            id: conversation.id,
            encryptedTitle: try engine.sealString(title, with: key),
            createdAt: conversation.createdAt,
            updatedAt: conversation.updatedAt,
            isPinned: false,
            isArchived: false,
            providerID: providerID,
            modelID: modelID
        )
        try await store.insertConversation(snapshot)
        return conversation
    }

    func rename(id: UUID, title: String) async throws {
        let key = try keys.key(for: id)
        try await store.updateConversation(
            id: id,
            encryptedTitle: try engine.sealString(title, with: key),
            touchUpdatedAt: false
        )
    }

    func setPinned(id: UUID, pinned: Bool) async throws {
        try await store.updateConversation(id: id, isPinned: pinned, touchUpdatedAt: false)
    }

    func setArchived(id: UUID, archived: Bool) async throws {
        try await store.updateConversation(id: id, isArchived: archived, touchUpdatedAt: false)
    }

    func setModel(id: UUID, providerID: String, modelID: String) async throws {
        try await store.updateConversation(
            id: id,
            providerID: providerID,
            modelID: modelID,
            touchUpdatedAt: false
        )
    }

    func delete(id: UUID) async throws {
        try await store.deleteConversation(id: id)
        try keys.deleteKey(for: id)
    }

    func search(query: String) async throws -> [Conversation] {
        // Titles are ciphertext in the store, so matching must happen after
        // in-memory decryption. Conversation counts are small; fine.
        return try await conversations(includeArchived: true)
            .filter { $0.title.localizedStandardContains(query) }
    }

    private func decrypt(_ snapshot: ConversationSnapshot) throws -> Conversation {
        let key = try keys.key(for: snapshot.id)
        return Conversation(
            id: snapshot.id,
            title: try engine.openString(snapshot.encryptedTitle, with: key),
            createdAt: snapshot.createdAt,
            updatedAt: snapshot.updatedAt,
            isPinned: snapshot.isPinned,
            isArchived: snapshot.isArchived,
            providerID: snapshot.providerID,
            modelID: snapshot.modelID
        )
    }
}
