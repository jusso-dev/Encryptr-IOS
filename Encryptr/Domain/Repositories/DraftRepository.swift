import Foundation

/// Per-conversation composer drafts, stored encrypted like messages.
protocol DraftRepository: Sendable {
    func draft(for conversationID: UUID) async throws -> String?
    func saveDraft(_ text: String, for conversationID: UUID) async throws
    func clearDraft(for conversationID: UUID) async throws
}
