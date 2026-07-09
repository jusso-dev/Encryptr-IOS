import Foundation

struct SwiftDataDraftRepository: DraftRepository {
    private let store: PersistenceStore
    private let keys: ConversationKeyStore
    private let engine: any CryptoEngine

    init(store: PersistenceStore, keys: ConversationKeyStore, engine: any CryptoEngine) {
        self.store = store
        self.keys = keys
        self.engine = engine
    }

    func draft(for conversationID: UUID) async throws -> String? {
        guard let encrypted = try await store.draft(for: conversationID) else { return nil }
        let key = try keys.key(for: conversationID)
        return try engine.openString(encrypted, with: key)
    }

    func saveDraft(_ text: String, for conversationID: UUID) async throws {
        guard !text.isEmpty else {
            try await store.clearDraft(for: conversationID)
            return
        }
        let key = try keys.key(for: conversationID)
        try await store.saveDraft(try engine.sealString(text, with: key), for: conversationID)
    }

    func clearDraft(for conversationID: UUID) async throws {
        try await store.clearDraft(for: conversationID)
    }
}
