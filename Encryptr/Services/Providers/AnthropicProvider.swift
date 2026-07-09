import Foundation

/// Anthropic Messages API adapter (SSE streaming).
struct AnthropicProvider: AIProvider {
    let descriptor = ProviderDescriptor(
        id: "anthropic",
        displayName: "Anthropic",
        defaultModels: [
            AIModel(id: "claude-fable-5", displayName: "Claude Fable 5", providerID: "anthropic"),
            AIModel(id: "claude-sonnet-5", displayName: "Claude Sonnet 5", providerID: "anthropic"),
            AIModel(id: "claude-haiku-4-5-20251001", displayName: "Claude Haiku 4.5", providerID: "anthropic"),
        ],
        requiresAPIKey: true
    )

    private let session: URLSession
    private let secrets: any SecretStore
    private let baseURL: URL

    init(session: URLSession, secrets: any SecretStore, baseURL: URL = URL(string: "https://api.anthropic.com/v1/")!) {
        self.session = session
        self.secrets = secrets
        self.baseURL = baseURL
    }

    private struct RequestBody: Encodable {
        let model: String
        let maxTokens: Int
        let system: String?
        let messages: [ProviderSupport.WireMessage]
        let stream: Bool

        enum CodingKeys: String, CodingKey {
            case model
            case maxTokens = "max_tokens"
            case system
            case messages
            case stream
        }
    }

    private struct StreamEvent: Decodable {
        struct Delta: Decodable {
            let type: String?
            let text: String?
        }
        let type: String
        let delta: Delta?
    }

    func streamChat(
        messages: [Message],
        modelID: String
    ) async throws -> AsyncThrowingStream<ChatStreamEvent, Error> {
        let apiKey = try ProviderSupport.requireAPIKey(
            secrets, providerID: descriptor.id, displayName: descriptor.displayName
        )

        // Anthropic separates the system prompt from the turn list.
        let system = messages.first(where: { $0.role == .system })?.content
        let turns = messages.filter { $0.role != .system }

        var request = URLRequest(url: baseURL.appendingPathComponent("messages"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.httpBody = try JSONEncoder().encode(
            RequestBody(
                model: modelID,
                maxTokens: 4096,
                system: system,
                messages: ProviderSupport.wireMessages(turns),
                stream: true
            )
        )

        let (bytes, response) = try await session.bytes(for: request)
        try ProviderSupport.validate(response)

        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    continuation.yield(.thinking)
                    for try await line in bytes.lines {
                        guard let payload = SSEParser.payload(fromLine: line) else { continue }
                        guard let event = try? JSONDecoder().decode(StreamEvent.self, from: Data(payload.utf8)) else { continue }
                        switch event.type {
                        case "content_block_delta":
                            if let text = event.delta?.text {
                                continuation.yield(.token(text))
                            }
                        case "message_stop":
                            continuation.yield(.done)
                            continuation.finish()
                            return
                        default:
                            break
                        }
                    }
                    continuation.yield(.done)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
