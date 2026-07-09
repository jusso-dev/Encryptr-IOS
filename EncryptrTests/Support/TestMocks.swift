import Foundation
@testable import Encryptr

/// In-memory message repository. Stores messages verbatim (no encryption) so
/// domain-layer tests can assert on behaviour without a live SwiftData stack.
actor MockMessageRepository: MessageRepository {
    private var store: [UUID: Message] = [:]

    func messages(in conversationID: UUID) async throws -> [Message] {
        store.values
            .filter { $0.conversationID == conversationID }
            .sorted { $0.createdAt < $1.createdAt }
    }

    func save(_ message: Message) async throws {
        store[message.id] = message
    }

    func update(_ message: Message) async throws {
        store[message.id] = message
    }

    func delete(id: UUID) async throws {
        store[id] = nil
    }

    func deleteAll(in conversationID: UUID) async throws {
        store = store.filter { $0.value.conversationID != conversationID }
    }

    func queuedMessages() async throws -> [Message] {
        store.values
            .filter { $0.status == .queued }
            .sorted { $0.createdAt < $1.createdAt }
    }

    func search(query: String, in conversationID: UUID?) async throws -> [Message] {
        store.values.filter {
            (conversationID == nil || $0.conversationID == conversationID)
                && $0.content.localizedCaseInsensitiveContains(query)
        }
    }

    // Test-only helpers.
    func count() -> Int { store.count }
    func message(_ id: UUID) -> Message? { store[id] }
}

/// In-memory conversation repository for domain tests.
actor MockConversationRepository: ConversationRepository {
    private var store: [UUID: Conversation] = [:]

    func conversations(includeArchived: Bool) async throws -> [Conversation] {
        store.values
            .filter { includeArchived || !$0.isArchived }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    func conversation(id: UUID) async throws -> Conversation? { store[id] }

    func create(title: String, providerID: String, modelID: String) async throws -> Conversation {
        let conversation = Conversation(title: title, providerID: providerID, modelID: modelID)
        store[conversation.id] = conversation
        return conversation
    }

    func rename(id: UUID, title: String) async throws {
        store[id]?.title = title
    }

    func setPinned(id: UUID, pinned: Bool) async throws {
        store[id]?.isPinned = pinned
    }

    func setArchived(id: UUID, archived: Bool) async throws {
        store[id]?.isArchived = archived
    }

    func setModel(id: UUID, providerID: String, modelID: String) async throws {
        store[id]?.providerID = providerID
        store[id]?.modelID = modelID
    }

    func delete(id: UUID) async throws {
        store[id] = nil
    }

    func search(query: String) async throws -> [Conversation] {
        store.values.filter { $0.title.localizedCaseInsensitiveContains(query) }
    }

    // Test-only helper: seed a conversation with a fixed identity.
    func insert(_ conversation: Conversation) {
        store[conversation.id] = conversation
    }
}

/// Connectivity stub with a settable online flag.
struct StubConnectivity: ConnectivityObserving {
    let online: Bool
    var isOnline: Bool { get async { online } }
}
