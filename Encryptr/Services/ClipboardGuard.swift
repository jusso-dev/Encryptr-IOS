import UIKit

/// Copies text with an automatic expiry so decrypted message content does
/// not linger on the pasteboard (or sync to other devices via Universal
/// Clipboard).
@MainActor
struct ClipboardGuard {
    /// Seconds before the pasteboard entry self-destructs.
    var expiry: TimeInterval = 60

    func copy(_ text: String) {
        UIPasteboard.general.setItems(
            [[UTTypeUTF8PlainText: text]],
            options: [
                .localOnly: true,
                .expirationDate: Date.now.addingTimeInterval(expiry),
            ]
        )
    }
}

private let UTTypeUTF8PlainText = "public.utf8-plain-text"
