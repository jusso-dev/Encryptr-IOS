import Foundation

/// Provider-agnostic streaming events. Every AI provider adapter translates
/// its wire format into this shape, so the UI never knows which backend
/// produced the tokens.
enum ChatStreamEvent: Sendable, Equatable {
    /// Model is processing but has not emitted visible tokens yet.
    case thinking
    /// A chunk of assistant output.
    case token(String)
    /// Stream completed normally.
    case done
}
