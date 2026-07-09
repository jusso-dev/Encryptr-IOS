import CryptoKit
import Foundation

struct SwiftDataMessageRepository: MessageRepository {
    private let store: PersistenceStore
    private let keys: ConversationKeyStore
    private let engine: any CryptoEngine

    init(store: PersistenceStore, keys: ConversationKeyStore, engine: any CryptoEngine) {
        self.store = store
        self.keys = keys
        self.engine = engine
    }

    func messages(in conversationID: UUID) async throws -> [Message] {
        let key = try keys.key(for: conversationID)
        return try await store.messages(in: conversationID)
            .compactMap { try? decrypt($0, with: key) }
    }

    func save(_ message: Message) async throws {
        try await store.upsertMessage(encrypt(message))
    }

    func update(_ message: Message) async throws {
        try await store.upsertMessage(encrypt(message))
    }

    func delete(id: UUID) async throws {
        try await store.deleteMessage(id: id)
    }

    func deleteAll(in conversationID: UUID) async throws {
        try await store.deleteMessages(in: conversationID)
    }

    func queuedMessages() async throws -> [Message] {
        try await store.messagesWithStatus(MessageStatus.queued.rawValue)
            .compactMap { snapshot in
                guard let key = try? keys.key(for: snapshot.conversationID) else { return nil }
                return try? decrypt(snapshot, with: key)
            }
    }

    func search(query: String, in conversationID: UUID?) async throws -> [Message] {
        guard !query.isEmpty else { return [] }

        let snapshots: [MessageSnapshot]
        if let conversationID {
            snapshots = try await store.messages(in: conversationID)
        } else {
            snapshots = try await store.allMessages()
        }
        // Decrypt-then-match keeps plaintext out of any index. Costs a linear
        // scan; acceptable at chat-history scale.
        return snapshots.compactMap { snapshot in
            guard let key = try? keys.key(for: snapshot.conversationID),
                  let message = try? decrypt(snapshot, with: key),
                  message.content.localizedStandardContains(query)
            else { return nil }
            return message
        }
    }

    private func encrypt(_ message: Message) throws -> MessageSnapshot {
        let key = try keys.key(for: message.conversationID)
        return MessageSnapshot(
            id: message.id,
            conversationID: message.conversationID,
            encryptedContent: try engine.sealString(message.content, with: key),
            roleRaw: message.role.rawValue,
            statusRaw: message.status.rawValue,
            createdAt: message.createdAt,
            modelID: message.modelID
        )
    }

    private func decrypt(_ snapshot: MessageSnapshot, with key: SymmetricKey) throws -> Message {
        Message(
            id: snapshot.id,
            conversationID: snapshot.conversationID,
            role: MessageRole(rawValue: snapshot.roleRaw) ?? .user,
            content: try engine.openString(snapshot.encryptedContent, with: key),
            createdAt: snapshot.createdAt,
            status: MessageStatus(rawValue: snapshot.statusRaw) ?? .sent,
            modelID: snapshot.modelID
        )
    }
}
