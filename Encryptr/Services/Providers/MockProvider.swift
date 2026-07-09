import Foundation

/// Deterministic offline provider used by previews, UI demos without API
/// keys, and tests. Streams a canned markdown response word by word.
struct MockProvider: AIProvider {
    let descriptor = ProviderDescriptor(
        id: "mock",
        displayName: "Demo (Offline)",
        defaultModels: [
            AIModel(id: "demo-1", displayName: "Demo Model", providerID: "mock")
        ],
        requiresAPIKey: false
    )

    var response: String
    var tokenDelay: Duration

    init(
        response: String = Self.defaultResponse,
        tokenDelay: Duration = .milliseconds(30)
    ) {
        self.response = response
        self.tokenDelay = tokenDelay
    }

    static let defaultResponse = """
    Here's a quick demo of **Encryptr** rendering.

    ```swift
    let key = SymmetricKey(size: .bits256)
    let sealed = try AES.GCM.seal(plaintext, using: key)
    ```

    - End-to-end encrypted
    - Streaming markdown
    - Provider-agnostic

    Everything you read here was decrypted in memory on your device.
    """

    func streamChat(
        messages: [Message],
        modelID: String
    ) async throws -> AsyncThrowingStream<ChatStreamEvent, Error> {
        let words = response.split(separator: " ", omittingEmptySubsequences: false)
        let delay = tokenDelay
        return AsyncThrowingStream { continuation in
            let task = Task {
                continuation.yield(.thinking)
                try? await Task.sleep(for: .milliseconds(350))
                for (index, word) in words.enumerated() {
                    guard !Task.isCancelled else { break }
                    continuation.yield(.token(index == 0 ? String(word) : " " + word))
                    try? await Task.sleep(for: delay)
                }
                continuation.yield(.done)
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
