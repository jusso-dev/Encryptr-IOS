import Foundation

/// The single abstraction the app has over any AI backend. Adapters exist
/// for OpenAI, Anthropic, and Ollama; adding a provider means implementing
/// this protocol and registering a descriptor — no UI changes.
protocol AIProvider: Sendable {
    var descriptor: ProviderDescriptor { get }

    /// Streams a chat completion. The transcript arrives in plaintext
    /// (decrypted in memory); adapters must never persist it.
    func streamChat(
        messages: [Message],
        modelID: String
    ) async throws -> AsyncThrowingStream<ChatStreamEvent, Error>
}

/// Reports network reachability to the domain layer.
protocol ConnectivityObserving: Sendable {
    var isOnline: Bool { get async }
}

enum ProviderError: LocalizedError, Equatable {
    case unknownProvider(String)
    case missingAPIKey(provider: String)
    case invalidResponse
    case rateLimited
    case serverError(status: Int)

    var errorDescription: String? {
        switch self {
        case .unknownProvider(let id):
            return String(localized: "Unknown AI provider “\(id)”.")
        case .missingAPIKey(let provider):
            return String(localized: "No API key configured for \(provider). Add one in Settings → Developer.")
        case .invalidResponse:
            return String(localized: "The AI provider returned an unreadable response.")
        case .rateLimited:
            return String(localized: "Rate limited. Try again shortly.")
        case .serverError(let status):
            return String(localized: "Provider error (HTTP \(status)).")
        }
    }
}
