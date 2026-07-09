import Foundation

/// Flushes messages that were composed offline. Messages land in the queue
/// with `.queued` status (SendMessageUseCase decides that); when
/// connectivity returns this service re-marks them `sent` so their
/// conversations resume normally on next open.
actor OfflineQueueService {
    private let messages: any MessageRepository
    private var flushTask: Task<Void, Never>?

    init(messages: any MessageRepository) {
        self.messages = messages
    }

    /// Wire up to `ConnectivityMonitor.onChange`.
    nonisolated func connectivityChanged(isOnline: Bool) {
        guard isOnline else { return }
        Task { await self.flush() }
    }

    func flush() async {
        // Coalesce: one flush at a time.
        guard flushTask == nil else { return }
        let task = Task { [messages] in
            guard let queued = try? await messages.queuedMessages() else { return }
            for var message in queued {
                message.status = .sent
                try? await messages.update(message)
            }
        }
        flushTask = task
        await task.value
        flushTask = nil
    }

    func queuedCount() async -> Int {
        (try? await messages.queuedMessages().count) ?? 0
    }
}
