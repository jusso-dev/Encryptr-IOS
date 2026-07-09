import Foundation

/// Message persistence. Implementations encrypt `content` with the owning
/// conversation's key before storage and decrypt on read.
protocol MessageRepository: Sendable {
    func messages(in conversationID: UUID) async throws -> [Message]
    func save(_ message: Message) async throws
    func update(_ message: Message) async throws
    func delete(id: UUID) async throws
    func deleteAll(in conversationID: UUID) async throws
    /// Messages waiting for connectivity, oldest first.
    func queuedMessages() async throws -> [Message]
    /// Full-text search across decrypted content. Decryption happens
    /// per-message inside the repository; nothing plaintext is indexed.
    func search(query: String, in conversationID: UUID?) async throws -> [Message]
}
