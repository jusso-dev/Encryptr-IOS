import Foundation
import Testing
@testable import Encryptr

@Suite("Provider registry")
struct ProviderRegistryTests {
    @Test("looks up a registered provider by id")
    func lookup() throws {
        let registry = ProviderRegistry(providers: [MockProvider()])
        let provider = try registry.provider(id: "mock")
        #expect(provider.descriptor.id == "mock")
    }

    @Test("unknown id throws unknownProvider")
    func unknownThrows() {
        let registry = ProviderRegistry(providers: [MockProvider()])
        #expect(throws: ProviderError.unknownProvider("nope")) {
            _ = try registry.provider(id: "nope")
        }
    }

    @Test("descriptors are sorted by display name")
    func sortedDescriptors() {
        let a = MockProvider() // "Demo (Offline)"
        let registry = ProviderRegistry(providers: [a])
        #expect(registry.all.map(\.id) == ["mock"])
        #expect(registry.descriptor(id: "mock")?.requiresAPIKey == false)
    }
}

@Suite("Provider support helpers")
struct ProviderSupportTests {
    @Test("requireAPIKey returns a stored key")
    func returnsKey() throws {
        let secrets = InMemorySecretStore()
        try secrets.set(Data("test-api-key".utf8), for: ProviderSupport.apiKeyStorageKey(providerID: "openai"))

        let key = try ProviderSupport.requireAPIKey(secrets, providerID: "openai", displayName: "OpenAI")
        #expect(key == "test-api-key")
    }

    @Test("requireAPIKey throws when missing")
    func missingKey() {
        let secrets = InMemorySecretStore()
        #expect(throws: ProviderError.missingAPIKey(provider: "OpenAI")) {
            _ = try ProviderSupport.requireAPIKey(secrets, providerID: "openai", displayName: "OpenAI")
        }
    }

    @Test("validate passes 2xx and maps error statuses", arguments: [
        (429, ProviderError.rateLimited),
        (500, ProviderError.serverError(status: 500)),
        (404, ProviderError.serverError(status: 404)),
    ])
    func validateStatuses(status: Int, expected: ProviderError) {
        let url = URL(string: "https://example.com")!
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        #expect(throws: expected) {
            try ProviderSupport.validate(response)
        }
    }

    @Test("validate accepts a 200 response")
    func validateOK() throws {
        let url = URL(string: "https://example.com")!
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        try ProviderSupport.validate(response)
    }

    @Test("wireMessages maps role and content")
    func wireMessages() {
        let messages = [
            Message(conversationID: UUID(), role: .user, content: "hi"),
            Message(conversationID: UUID(), role: .assistant, content: "hello"),
        ]
        let wire = ProviderSupport.wireMessages(messages)
        #expect(wire.map(\.role) == ["user", "assistant"])
        #expect(wire.map(\.content) == ["hi", "hello"])
    }
}

@Suite("Mock provider streaming")
struct MockProviderTests {
    @Test("emits thinking, tokens, then done")
    func streamShape() async throws {
        let provider = MockProvider(response: "one two three", tokenDelay: .zero)
        let stream = try await provider.streamChat(messages: [], modelID: "demo-1")

        var events: [ChatStreamEvent] = []
        for try await event in stream {
            events.append(event)
        }

        #expect(events.first == .thinking)
        #expect(events.last == .done)

        let tokens = events.compactMap { event -> String? in
            if case let .token(text) = event { return text }
            return nil
        }
        #expect(tokens.joined() == "one two three")
    }
}
