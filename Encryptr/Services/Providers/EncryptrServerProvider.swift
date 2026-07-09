import Foundation

/// AI provider that streams through the Encryptr backend's `/chat/stream`
/// WebSocket instead of talking to a model vendor directly.
///
/// Every prompt and response chunk is sealed with a per-connection AES-256-GCM
/// key derived from an ephemeral X25519 handshake (see `ClientStreamSession`),
/// so the transport is end-to-end encrypted between this device and the
/// server's provider egress — the backend proxies ciphertext frames and never
/// persists the conversation.
struct EncryptrServerProvider: AIProvider {
    let descriptor = ProviderDescriptor(
        id: "encryptr",
        displayName: "Encryptr Server",
        defaultModels: [
            AIModel(id: "server-default", displayName: "Server Default", providerID: "encryptr")
        ],
        requiresAPIKey: false
    )

    private let baseURL: URL
    private let session: URLSession
    private let tokens: any AccessTokenProviding

    init(baseURL: URL, session: URLSession, tokens: any AccessTokenProviding) {
        self.baseURL = baseURL
        self.session = session
        self.tokens = tokens
    }

    /// Encrypted prompt payload — the plaintext body sealed into a `prompt`
    /// frame. Matches the server's `PromptPayload`.
    private struct PromptPayload: Encodable {
        let messages: [ProviderSupport.WireMessage]
        let model: String?
    }

    func streamChat(
        messages: [Message],
        modelID: String
    ) async throws -> AsyncThrowingStream<ChatStreamEvent, Error> {
        guard let token = try await tokens.validAccessToken() else {
            throw APIError.unauthorized
        }
        let url = try Self.streamURL(baseURL: baseURL, token: token)
        let payload = PromptPayload(
            messages: ProviderSupport.wireMessages(messages),
            model: modelID.isEmpty ? nil : modelID
        )
        let promptData = try JSONEncoder().encode(payload)

        let task = session.webSocketTask(with: url)
        return AsyncThrowingStream { continuation in
            let pump = Task {
                do {
                    task.resume()
                    try await Self.run(task: task, promptData: promptData, into: continuation)
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
                task.cancel(with: .normalClosure, reason: nil)
            }
            continuation.onTermination = { _ in
                pump.cancel()
                task.cancel(with: .normalClosure, reason: nil)
            }
        }
    }

    /// Drives one prompt/response turn: handshake → prompt → chunk* → done.
    private static func run(
        task: URLSessionWebSocketTask,
        promptData: Data,
        into continuation: AsyncThrowingStream<ChatStreamEvent, Error>.Continuation
    ) async throws {
        // 1. Handshake: receive server_hello, derive session, send client_hello.
        guard case let .serverHello(serverKeyB64) = try await receiveFrame(task),
              let serverKey = Data(base64Encoded: serverKeyB64) else {
            throw ChatStreamCryptoError.invalidServerKey
        }
        let cryptoSession = try ClientStreamSession(serverPublicKey: serverKey)
        try await send(.clientHello(publicKey: cryptoSession.clientPublicKey.base64EncodedString()), over: task)

        // 2. Send the sealed prompt.
        continuation.yield(.thinking)
        let (ciphertext, nonce) = try cryptoSession.seal(promptData)
        try await send(
            .prompt(ciphertext: ciphertext.base64EncodedString(), nonce: nonce.base64EncodedString()),
            over: task
        )

        // 3. Read encrypted chunks until `done`.
        while true {
            try Task.checkCancellation()
            let frame = try await receiveFrame(task)
            switch frame {
            case .chunk(let ciphertextB64, let nonceB64):
                guard let chunkCiphertext = Data(base64Encoded: ciphertextB64),
                      let chunkNonce = Data(base64Encoded: nonceB64) else {
                    throw ChatStreamCryptoError.shortCiphertext
                }
                let plaintext = try cryptoSession.open(ciphertext: chunkCiphertext, nonce: chunkNonce)
                if let text = String(data: plaintext, encoding: .utf8), !text.isEmpty {
                    continuation.yield(.token(text))
                }
            case .done:
                continuation.yield(.done)
                return
            case .error(let code, _):
                throw Self.providerError(for: code)
            case .serverHello:
                // A second server_hello mid-stream is a protocol violation.
                throw ChatStreamCryptoError.unexpectedNonce
            }
        }
    }

    private static func send(_ frame: ClientFrame, over task: URLSessionWebSocketTask) async throws {
        let data = try JSONEncoder().encode(frame)
        guard let text = String(data: data, encoding: .utf8) else {
            throw APIError.decodingFailed
        }
        try await task.send(.string(text))
    }

    private static func receiveFrame(_ task: URLSessionWebSocketTask) async throws -> ServerFrame {
        let message = try await task.receive()
        let data: Data
        switch message {
        case .string(let text): data = Data(text.utf8)
        case .data(let raw): data = raw
        @unknown default: throw APIError.decodingFailed
        }
        return try JSONDecoder().decode(ServerFrame.self, from: data)
    }

    /// Maps a server `error` frame's code to a domain `ProviderError`.
    private static func providerError(for code: String) -> ProviderError {
        switch code {
        case "rate_limited": return .rateLimited
        case "session_expired", "session_revoked": return .serverError(status: 401)
        default: return .serverError(status: 500)
        }
    }

    /// Builds `ws(s)://…/chat/stream?token=…` from the HTTP base URL.
    static func streamURL(baseURL: URL, token: String) throws -> URL {
        guard var components = URLComponents(
            url: baseURL.appendingPathComponent("chat/stream"),
            resolvingAgainstBaseURL: false
        ) else {
            throw APIError.invalidURL
        }
        components.scheme = (components.scheme == "https") ? "wss" : "ws"
        components.queryItems = [URLQueryItem(name: "token", value: token)]
        guard let url = components.url else { throw APIError.invalidURL }
        return url
    }
}
