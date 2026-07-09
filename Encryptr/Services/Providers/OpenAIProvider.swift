import Foundation

/// OpenAI Chat Completions adapter (SSE streaming).
struct OpenAIProvider: AIProvider {
    let descriptor = ProviderDescriptor(
        id: "openai",
        displayName: "OpenAI",
        defaultModels: [
            AIModel(id: "gpt-4o", displayName: "GPT-4o", providerID: "openai"),
            AIModel(id: "gpt-4o-mini", displayName: "GPT-4o mini", providerID: "openai"),
        ],
        requiresAPIKey: true
    )

    private let session: URLSession
    private let secrets: any SecretStore
    private let baseURL: URL

    init(session: URLSession, secrets: any SecretStore, baseURL: URL = URL(string: "https://api.openai.com/v1/")!) {
        self.session = session
        self.secrets = secrets
        self.baseURL = baseURL
    }

    private struct RequestBody: Encodable {
        let model: String
        let messages: [ProviderSupport.WireMessage]
        let stream: Bool
    }

    private struct Chunk: Decodable {
        struct Choice: Decodable {
            struct Delta: Decodable { let content: String? }
            let delta: Delta
        }
        let choices: [Choice]
    }

    func streamChat(
        messages: [Message],
        modelID: String
    ) async throws -> AsyncThrowingStream<ChatStreamEvent, Error> {
        let apiKey = try ProviderSupport.requireAPIKey(
            secrets, providerID: descriptor.id, displayName: descriptor.displayName
        )

        var request = URLRequest(url: baseURL.appendingPathComponent("chat/completions"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(
            RequestBody(model: modelID, messages: ProviderSupport.wireMessages(messages), stream: true)
        )

        let (bytes, response) = try await session.bytes(for: request)
        try ProviderSupport.validate(response)

        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    continuation.yield(.thinking)
                    for try await line in bytes.lines {
                        guard let payload = SSEParser.payload(fromLine: line) else { continue }
                        if payload == SSEParser.terminator { break }
                        if let chunk = try? JSONDecoder().decode(Chunk.self, from: Data(payload.utf8)),
                           let token = chunk.choices.first?.delta.content {
                            continuation.yield(.token(token))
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
