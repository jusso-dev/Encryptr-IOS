import Foundation

/// Shared plumbing for HTTP-streaming provider adapters.
enum ProviderSupport {
    /// Provider API keys live in the Keychain under this prefix, never in
    /// UserDefaults and never bundled into the binary.
    static func apiKeyStorageKey(providerID: String) -> String {
        "provider.apikey.\(providerID)"
    }

    static func requireAPIKey(
        _ secrets: any SecretStore,
        providerID: String,
        displayName: String
    ) throws -> String {
        guard let data = try? secrets.data(for: apiKeyStorageKey(providerID: providerID)),
              let key = String(data: data, encoding: .utf8),
              !key.isEmpty
        else {
            throw ProviderError.missingAPIKey(provider: displayName)
        }
        return key
    }

    static func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else {
            throw ProviderError.invalidResponse
        }
        switch http.statusCode {
        case 200..<300: return
        case 429: throw ProviderError.rateLimited
        default: throw ProviderError.serverError(status: http.statusCode)
        }
    }

    /// Wire-format message shared by the OpenAI-compatible providers.
    struct WireMessage: Codable {
        let role: String
        let content: String
    }

    static func wireMessages(_ messages: [Message]) -> [WireMessage] {
        messages.map { WireMessage(role: $0.role.rawValue, content: $0.content) }
    }
}
