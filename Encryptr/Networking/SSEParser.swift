import Foundation

/// Incremental Server-Sent-Events line parser. OpenAI, Anthropic, and Ollama
/// all stream over HTTP; this turns their byte streams into discrete
/// `data:` payloads without buffering whole responses.
struct SSEParser: Sendable {
    /// Extracts the payload from one SSE line, or nil for comments,
    /// event names, and blank keep-alives.
    static func payload(fromLine line: String) -> String? {
        guard line.hasPrefix("data:") else { return nil }
        let payload = line.dropFirst("data:".count).trimmingCharacters(in: .whitespaces)
        return payload.isEmpty ? nil : payload
    }

    static let terminator = "[DONE]"
}
