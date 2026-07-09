import Foundation
import Testing
@testable import Encryptr

@Suite("Send message use case")
struct SendMessageUseCaseTests {
    private struct Subject {
        let useCase: SendMessageUseCase
        let messages: MockMessageRepository
        let conversations: MockConversationRepository
    }

    private func makeSubject(online: Bool) -> Subject {
        let messages = MockMessageRepository()
        let conversations = MockConversationRepository()
        let registry = ProviderRegistry(providers: [MockProvider(tokenDelay: .zero)])
        let useCase = SendMessageUseCase(
            messages: messages,
            conversations: conversations,
            providers: registry,
            connectivity: StubConnectivity(online: online)
        )
        return Subject(useCase: useCase, messages: messages, conversations: conversations)
    }

    @Test("staged message is sent when online")
    func stagedOnline() async throws {
        let subject = makeSubject(online: true)
        let conversation = Conversation(title: "New Chat", providerID: "mock", modelID: "demo-1")

        let staged = try await subject.useCase.stageUserMessage("hello", in: conversation)

        #expect(staged.status == .sent)
        #expect(staged.role == .user)
        #expect(await subject.messages.count() == 1)
    }

    @Test("staged message is queued when offline")
    func stagedOffline() async throws {
        let subject = makeSubject(online: false)
        let conversation = Conversation(title: "New Chat", providerID: "mock", modelID: "demo-1")

        let staged = try await subject.useCase.stageUserMessage("offline note", in: conversation)
        #expect(staged.status == .queued)
    }

    @Test("streamResponse routes through the conversation's provider")
    func streamRoutes() async throws {
        let subject = makeSubject(online: true)
        let conversation = Conversation(title: "New Chat", providerID: "mock", modelID: "demo-1")

        let stream = try await subject.useCase.streamResponse(for: conversation, transcript: [])
        var sawDone = false
        for try await event in stream where event == .done { sawDone = true }
        #expect(sawDone)
    }

    @Test("finalizing the first reply titles the conversation from the opener")
    func autoTitle() async throws {
        let subject = makeSubject(online: true)
        var conversation = Conversation(title: "New Chat", providerID: "mock", modelID: "demo-1")
        conversation.title = String(localized: "New Chat")
        await subject.conversations.insert(conversation)

        _ = try await subject.useCase.stageUserMessage("What is elliptic curve cryptography?", in: conversation)

        let assistant = Message(
            conversationID: conversation.id,
            role: .assistant,
            content: "ECC is...",
            status: .streaming
        )
        try await subject.useCase.finalizeAssistantMessage(assistant, in: conversation)

        let stored = try await subject.messages.messages(in: conversation.id)
        #expect(stored.contains { $0.role == .assistant && $0.status == .sent })

        let renamed = try await subject.conversations.conversation(id: conversation.id)
        #expect(renamed?.title == "What is elliptic curve cryptography?")
    }
}

@Suite("Offline queue service")
struct OfflineQueueServiceTests {
    @Test("flush promotes queued messages to sent")
    func flushPromotes() async throws {
        let messages = MockMessageRepository()
        let conversationID = UUID()
        try await messages.save(Message(conversationID: conversationID, role: .user, content: "a", status: .queued))
        try await messages.save(Message(conversationID: conversationID, role: .user, content: "b", status: .queued))

        let service = OfflineQueueService(messages: messages)
        #expect(await service.queuedCount() == 2)

        await service.flush()

        #expect(await service.queuedCount() == 0)
    }

    @Test("connectivityChanged ignores going offline")
    func ignoresOffline() async throws {
        let messages = MockMessageRepository()
        try await messages.save(Message(conversationID: UUID(), role: .user, content: "a", status: .queued))

        let service = OfflineQueueService(messages: messages)
        service.connectivityChanged(isOnline: false)

        // No flush scheduled; the queued message remains.
        #expect(await service.queuedCount() == 1)
    }
}
