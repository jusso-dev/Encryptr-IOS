import Foundation
import Observation

/// Drives one chat screen: transcript, composer, streaming state.
@Observable
@MainActor
final class ChatViewModel {
    enum StreamingPhase: Equatable {
        case idle
        /// Request sent, no tokens yet — show the thinking animation.
        case thinking
        /// Tokens flowing.
        case streaming
    }

    private(set) var conversation: Conversation
    private(set) var messages: [Message] = []
    private(set) var phase: StreamingPhase = .idle
    /// Assistant text accumulated during the current stream.
    private(set) var streamingText = ""
    var composerText = ""
    var errorMessage: String?

    private let sendUseCase: SendMessageUseCase
    private let messageRepository: any MessageRepository
    private let drafts: any DraftRepository
    private var streamTask: Task<Void, Never>?

    init(
        conversation: Conversation,
        sendUseCase: SendMessageUseCase,
        messageRepository: any MessageRepository,
        drafts: any DraftRepository
    ) {
        self.conversation = conversation
        self.sendUseCase = sendUseCase
        self.messageRepository = messageRepository
        self.drafts = drafts
    }

    var isStreaming: Bool { phase != .idle }
    var canSend: Bool {
        !composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isStreaming
    }

    func load() async {
        do {
            messages = try await messageRepository.messages(in: conversation.id)
            if composerText.isEmpty, let draft = try await drafts.draft(for: conversation.id) {
                composerText = draft
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func persistDraft() async {
        try? await drafts.saveDraft(composerText, for: conversation.id)
    }

    func send() {
        let text = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isStreaming else { return }
        composerText = ""
        Task { try? await drafts.clearDraft(for: conversation.id) }

        streamTask = Task { await run(userText: text) }
    }

    /// Stop generation: keeps whatever streamed so far as the reply.
    func stopStreaming() {
        streamTask?.cancel()
    }

    /// Re-runs the last user prompt (e.g. after a failure or to regenerate).
    func regenerate() {
        guard !isStreaming,
              let lastUser = messages.last(where: { $0.role == .user })
        else { return }
        // Drop trailing assistant reply so the transcript reads naturally.
        if let lastAssistant = messages.last, lastAssistant.role == .assistant {
            Task { try? await messageRepository.delete(id: lastAssistant.id) }
            messages.removeAll { $0.id == lastAssistant.id }
        }
        streamTask = Task { await run(userText: lastUser.content, persistUserMessage: false) }
    }

    /// Replaces a previous user message and regenerates from there.
    func edit(_ message: Message, newText: String) {
        guard message.role == .user, !isStreaming else { return }
        // Remove the edited message and everything after it.
        if let index = messages.firstIndex(where: { $0.id == message.id }) {
            let removed = messages[index...]
            messages.removeSubrange(index...)
            Task {
                for message in removed {
                    try? await messageRepository.delete(id: message.id)
                }
            }
        }
        composerText = newText
        send()
    }

    func delete(_ message: Message) async {
        try? await messageRepository.delete(id: message.id)
        messages.removeAll { $0.id == message.id }
    }

    private func run(userText: String, persistUserMessage: Bool = true) async {
        errorMessage = nil
        phase = .thinking
        streamingText = ""
        defer {
            phase = .idle
            streamingText = ""
        }

        do {
            if persistUserMessage {
                let userMessage = try await sendUseCase.stageUserMessage(userText, in: conversation)
                messages.append(userMessage)
                guard userMessage.status != .queued else {
                    // Offline: message waits in the queue; no stream to run.
                    errorMessage = String(localized: "You're offline. Message queued.")
                    return
                }
            }

            let stream = try await sendUseCase.streamResponse(for: conversation, transcript: messages)
            for try await event in stream {
                if Task.isCancelled { break }
                switch event {
                case .thinking:
                    phase = .thinking
                case .token(let token):
                    phase = .streaming
                    streamingText += token
                case .done:
                    break
                }
            }

            guard !streamingText.isEmpty else { return }
            let assistant = Message(
                conversationID: conversation.id,
                role: .assistant,
                content: streamingText,
                status: .sent,
                modelID: conversation.modelID
            )
            try await sendUseCase.finalizeAssistantMessage(assistant, in: conversation)
            messages.append(assistant)
        } catch is CancellationError {
            await persistPartialReply()
        } catch {
            errorMessage = error.localizedDescription
            await persistPartialReply()
        }
    }

    /// A stopped or failed stream still keeps its partial output.
    private func persistPartialReply() async {
        guard !streamingText.isEmpty else { return }
        let assistant = Message(
            conversationID: conversation.id,
            role: .assistant,
            content: streamingText,
            status: .sent,
            modelID: conversation.modelID
        )
        try? await sendUseCase.finalizeAssistantMessage(assistant, in: conversation)
        messages.append(assistant)
    }
}
