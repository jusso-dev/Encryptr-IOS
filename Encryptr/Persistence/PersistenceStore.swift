import Foundation
import SwiftData

/// Single serialized gateway to the SwiftData container. Everything in and
/// out is a Sendable snapshot; ciphertext in, ciphertext out.
@ModelActor
actor PersistenceStore {

    // MARK: - Conversations

    func conversations(includeArchived: Bool) throws -> [ConversationSnapshot] {
        var descriptor = FetchDescriptor<ConversationRecord>(
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        if !includeArchived {
            descriptor.predicate = #Predicate { !$0.isArchived }
        }
        return try modelContext.fetch(descriptor).map(Self.snapshot)
    }

    func conversation(id: UUID) throws -> ConversationSnapshot? {
        try fetchConversation(id: id).map(Self.snapshot)
    }

    func insertConversation(_ snapshot: ConversationSnapshot) throws {
        let record = ConversationRecord(
            id: snapshot.id,
            encryptedTitle: snapshot.encryptedTitle,
            createdAt: snapshot.createdAt,
            updatedAt: snapshot.updatedAt,
            isPinned: snapshot.isPinned,
            isArchived: snapshot.isArchived,
            providerID: snapshot.providerID,
            modelID: snapshot.modelID
        )
        modelContext.insert(record)
        try modelContext.save()
    }

    func updateConversation(
        id: UUID,
        encryptedTitle: Data? = nil,
        isPinned: Bool? = nil,
        isArchived: Bool? = nil,
        providerID: String? = nil,
        modelID: String? = nil,
        touchUpdatedAt: Bool = true
    ) throws {
        guard let record = try fetchConversation(id: id) else { return }
        if let encryptedTitle { record.encryptedTitle = encryptedTitle }
        if let isPinned { record.isPinned = isPinned }
        if let isArchived { record.isArchived = isArchived }
        if let providerID { record.providerID = providerID }
        if let modelID { record.modelID = modelID }
        if touchUpdatedAt { record.updatedAt = .now }
        try modelContext.save()
    }

    func deleteConversation(id: UUID) throws {
        guard let record = try fetchConversation(id: id) else { return }
        modelContext.delete(record) // cascades to messages and draft
        try modelContext.save()
    }

    // MARK: - Messages

    func messages(in conversationID: UUID) throws -> [MessageSnapshot] {
        let descriptor = FetchDescriptor<MessageRecord>(
            predicate: #Predicate { $0.conversationID == conversationID },
            sortBy: [SortDescriptor(\.createdAt, order: .forward)]
        )
        return try modelContext.fetch(descriptor).map(Self.snapshot)
    }

    func allMessages() throws -> [MessageSnapshot] {
        let descriptor = FetchDescriptor<MessageRecord>(
            sortBy: [SortDescriptor(\.createdAt, order: .forward)]
        )
        return try modelContext.fetch(descriptor).map(Self.snapshot)
    }

    func messagesWithStatus(_ statusRaw: String) throws -> [MessageSnapshot] {
        let descriptor = FetchDescriptor<MessageRecord>(
            predicate: #Predicate { $0.statusRaw == statusRaw },
            sortBy: [SortDescriptor(\.createdAt, order: .forward)]
        )
        return try modelContext.fetch(descriptor).map(Self.snapshot)
    }

    /// Insert-or-replace by message ID, and bump the parent conversation's
    /// recency so list ordering stays correct.
    func upsertMessage(_ snapshot: MessageSnapshot) throws {
        if let existing = try fetchMessage(id: snapshot.id) {
            existing.encryptedContent = snapshot.encryptedContent
            existing.statusRaw = snapshot.statusRaw
            existing.modelID = snapshot.modelID
        } else {
            let record = MessageRecord(
                id: snapshot.id,
                conversationID: snapshot.conversationID,
                encryptedContent: snapshot.encryptedContent,
                roleRaw: snapshot.roleRaw,
                statusRaw: snapshot.statusRaw,
                createdAt: snapshot.createdAt,
                modelID: snapshot.modelID
            )
            record.conversation = try fetchConversation(id: snapshot.conversationID)
            modelContext.insert(record)
        }
        try updateConversation(id: snapshot.conversationID)
    }

    func deleteMessage(id: UUID) throws {
        guard let record = try fetchMessage(id: id) else { return }
        modelContext.delete(record)
        try modelContext.save()
    }

    func deleteMessages(in conversationID: UUID) throws {
        try modelContext.delete(
            model: MessageRecord.self,
            where: #Predicate { $0.conversationID == conversationID }
        )
        try modelContext.save()
    }

    // MARK: - Drafts

    func draft(for conversationID: UUID) throws -> Data? {
        try fetchDraft(conversationID: conversationID)?.encryptedText
    }

    func saveDraft(_ encryptedText: Data, for conversationID: UUID) throws {
        if let record = try fetchDraft(conversationID: conversationID) {
            record.encryptedText = encryptedText
            record.updatedAt = .now
        } else {
            let record = DraftRecord(
                conversationID: conversationID,
                encryptedText: encryptedText,
                updatedAt: .now
            )
            record.conversation = try fetchConversation(id: conversationID)
            modelContext.insert(record)
        }
        try modelContext.save()
    }

    func clearDraft(for conversationID: UUID) throws {
        guard let record = try fetchDraft(conversationID: conversationID) else { return }
        modelContext.delete(record)
        try modelContext.save()
    }

    /// Nukes every record. Used by "Delete Local Data".
    func deleteEverything() throws {
        try modelContext.delete(model: MessageRecord.self)
        try modelContext.delete(model: DraftRecord.self)
        try modelContext.delete(model: ConversationRecord.self)
        try modelContext.save()
    }

    // MARK: - Private fetch helpers

    private func fetchConversation(id: UUID) throws -> ConversationRecord? {
        var descriptor = FetchDescriptor<ConversationRecord>(
            predicate: #Predicate { $0.id == id }
        )
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func fetchMessage(id: UUID) throws -> MessageRecord? {
        var descriptor = FetchDescriptor<MessageRecord>(
            predicate: #Predicate { $0.id == id }
        )
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func fetchDraft(conversationID: UUID) throws -> DraftRecord? {
        var descriptor = FetchDescriptor<DraftRecord>(
            predicate: #Predicate { $0.conversationID == conversationID }
        )
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private static func snapshot(_ record: ConversationRecord) -> ConversationSnapshot {
        ConversationSnapshot(
            id: record.id,
            encryptedTitle: record.encryptedTitle,
            createdAt: record.createdAt,
            updatedAt: record.updatedAt,
            isPinned: record.isPinned,
            isArchived: record.isArchived,
            providerID: record.providerID,
            modelID: record.modelID
        )
    }

    private static func snapshot(_ record: MessageRecord) -> MessageSnapshot {
        MessageSnapshot(
            id: record.id,
            conversationID: record.conversationID,
            encryptedContent: record.encryptedContent,
            roleRaw: record.roleRaw,
            statusRaw: record.statusRaw,
            createdAt: record.createdAt,
            modelID: record.modelID
        )
    }
}

extension PersistenceStore {
    /// Production container on disk; throwaway in-memory container for
    /// tests and previews.
    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        if !inMemory {
            try FileManager.default.createDirectory(
                at: URL.applicationSupportDirectory,
                withIntermediateDirectories: true
            )
        }
        let schema = Schema([ConversationRecord.self, MessageRecord.self, DraftRecord.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}
