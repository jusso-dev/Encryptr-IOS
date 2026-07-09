import Foundation
import Network

/// NWPathMonitor wrapper conforming to the domain's `ConnectivityObserving`.
final class ConnectivityMonitor: ConnectivityObserving, @unchecked Sendable {
    private let monitor = NWPathMonitor()
    private let lock = NSLock()
    private var online = true
    private var changeHandlers: [@Sendable (Bool) -> Void] = []

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let isOnline = path.status == .satisfied
            let handlers = self.lock.withLock {
                self.online = isOnline
                return self.changeHandlers
            }
            handlers.forEach { $0(isOnline) }
        }
        monitor.start(queue: DispatchQueue(label: "com.justinmiddler.encryptr.connectivity"))
    }

    var isOnline: Bool {
        lock.withLock { online }
    }

    /// Registers a callback fired on every connectivity change. Used by the
    /// offline queue to flush when the network returns.
    func onChange(_ handler: @escaping @Sendable (Bool) -> Void) {
        lock.withLock { changeHandlers.append(handler) }
    }

    deinit {
        monitor.cancel()
    }
}
