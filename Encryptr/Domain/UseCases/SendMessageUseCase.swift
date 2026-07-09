import Foundation

/// Orchestrates one send/response round trip:
/// persist user message → stream assistant reply → persist final reply.
/// Encryption is invisible here; repositories handle it at their boundary.
struct SendMessageUseCase: Sendable {
    private let messages: any MessageRepository
    private let conversations: any ConversationRepository
    private let providers: ProviderRegistry
    private let connectivity: any ConnectivityObserving

    init(
        messages: any MessageRepository,
        conversations: any ConversationRepository,
        providers: ProviderRegistry,
        connectivity: any ConnectivityObserving
    ) {
        self.messages = messages
        self.conversations = conversations
        self.providers = providers
        self.connectivity = connectivity
    }

    /// Persists the outgoing user message. Returns the stored message,
    /// queued if the device is offline.
    func stageUserMessage(_ text: String, in conversation: Conversation) async throws -> Message {
        let status: MessageStatus = await connectivity.isOnline ? .sent : .queued
        let message = Message(
            conversationID: conversation.id,
            role: .user,
            content: text,
            status: status
        )
        try await messages.save(message)
        return message
    }

    /// Streams the assistant response for the current transcript.
    func streamResponse(
        for conversation: Conversation,
        transcript: [Message]
    ) async throws -> AsyncThrowingStream<ChatStreamEvent, Error> {
        let provider = try providers.provider(id: conversation.providerID)
        return try await provider.streamChat(
            messages: transcript,
            modelID: conversation.modelID
        )
    }

    /// Persists the completed assistant message and bumps conversation
    /// recency so it sorts to the top of the list.
    func finalizeAssistantMessage(_ message: Message, in conversation: Conversation) async throws {
        var final = message
        final.status = .sent
        try await messages.save(final)

        // First reply titles the conversation from the opening user prompt.
        if conversation.title == String(localized: "New Chat"),
           let opener = try await messages.messages(in: conversation.id).first(where: { $0.role == .user }) {
            let title = String(opener.content.prefix(48))
            try await conversations.rename(id: conversation.id, title: title)
        }
    }
}
