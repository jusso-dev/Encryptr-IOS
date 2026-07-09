import Foundation

/// Ollama adapter for local models. Streams NDJSON (one JSON object per
/// line) rather than SSE. No API key — the server is the user's own machine.
struct OllamaProvider: AIProvider {
    let descriptor = ProviderDescriptor(
        id: "ollama",
        displayName: "Ollama (Local)",
        defaultModels: [
            AIModel(id: "llama3.2", displayName: "Llama 3.2", providerID: "ollama"),
            AIModel(id: "mistral", displayName: "Mistral", providerID: "ollama"),
        ],
        requiresAPIKey: false
    )

    private let session: URLSession
    private let baseURL: URL

    init(session: URLSession, baseURL: URL = URL(string: "http://localhost:11434/")!) {
        self.session = session
        self.baseURL = baseURL
    }

    private struct RequestBody: Encodable {
        let model: String
        let messages: [ProviderSupport.WireMessage]
        let stream: Bool
    }

    private struct Chunk: Decodable {
        struct ChunkMessage: Decodable { let content: String }
        let message: ChunkMessage?
        let done: Bool
    }

    func streamChat(
        messages: [Message],
        modelID: String
    ) async throws -> AsyncThrowingStream<ChatStreamEvent, Error> {
        var request = URLRequest(url: baseURL.appendingPathComponent("api/chat"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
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
                        guard let chunk = try? JSONDecoder().decode(Chunk.self, from: Data(line.utf8)) else { continue }
                        if let content = chunk.message?.content, !content.isEmpty {
                            continuation.yield(.token(content))
                        }
                        if chunk.done { break }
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
