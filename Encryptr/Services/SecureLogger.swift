import Foundation
import os

/// Logging that can never leak message content. Only this wrapper is used
/// in the app; it has no API that accepts plaintext conversation content,
/// and dynamic values are `.private` so they are redacted in sysdiagnoses.
struct SecureLogger: Sendable {
    private let logger: Logger

    init(category: String) {
        self.logger = Logger(subsystem: "com.justinmiddler.encryptr", category: category)
    }

    func info(_ message: StaticString) {
        logger.info("\(message, privacy: .public)")
    }

    func error(_ message: StaticString, error: (any Error)? = nil) {
        if let error {
            // Error descriptions can contain user data → private.
            logger.error("\(message, privacy: .public): \(String(describing: error), privacy: .private)")
        } else {
            logger.error("\(message, privacy: .public)")
        }
    }

    func debug(_ message: StaticString) {
        #if DEBUG
        logger.debug("\(message, privacy: .public)")
        #endif
    }
}
