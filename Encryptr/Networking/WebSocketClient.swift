import Foundation
import os

/// Reconnecting WebSocket. Exposes a single AsyncStream of events; consumers
/// never see individual connection attempts. Reconnects with capped
/// exponential backoff and resubscribes transparently.
actor WebSocketClient {
    enum Event: Sendable {
        case connected
        case disconnected
        case text(String)
        case data(Data)
    }

    private let url: URL
    private let session: URLSession
    private let maxBackoff: TimeInterval = 30

    private var task: URLSessionWebSocketTask?
    private var receiveLoop: Task<Void, Never>?
    private var continuation: AsyncStream<Event>.Continuation?
    private var intentionalClose = false
    private var attempt = 0

    init(url: URL, session: URLSession) {
        self.url = url
        self.session = session
    }

    /// Connects and returns the event stream. Call once per client.
    func connect() -> AsyncStream<Event> {
        let (stream, continuation) = AsyncStream.makeStream(of: Event.self)
        self.continuation = continuation
        intentionalClose = false
        openSocket()
        return stream
    }

    func send(_ text: String) async throws {
        try await task?.send(.string(text))
    }

    func send(_ data: Data) async throws {
        try await task?.send(.data(data))
    }

    func close() {
        intentionalClose = true
        receiveLoop?.cancel()
        task?.cancel(with: .normalClosure, reason: nil)
        continuation?.finish()
        continuation = nil
    }

    private func openSocket() {
        let socket = session.webSocketTask(with: url)
        task = socket
        socket.resume()
        continuation?.yield(.connected)
        attempt = 0

        receiveLoop = Task { [weak self] in
            await self?.runReceiveLoop(socket)
        }
    }

    private func runReceiveLoop(_ socket: URLSessionWebSocketTask) async {
        while !Task.isCancelled {
            do {
                let message = try await socket.receive()
                switch message {
                case .string(let text): continuation?.yield(.text(text))
                case .data(let data): continuation?.yield(.data(data))
                @unknown default: break
                }
            } catch {
                continuation?.yield(.disconnected)
                await scheduleReconnect()
                return
            }
        }
    }

    private func scheduleReconnect() async {
        guard !intentionalClose else { return }
        attempt += 1
        // 1s, 2s, 4s … capped; jitter avoids thundering-herd reconnects.
        let delay = min(pow(2, Double(attempt - 1)), maxBackoff) * Double.random(in: 0.8...1.2)
        try? await Task.sleep(for: .seconds(delay))
        guard !intentionalClose else { return }
        openSocket()
    }
}
