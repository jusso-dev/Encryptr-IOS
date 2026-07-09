import SwiftUI
import UIKit

struct MessageBubbleView: View {
    let message: Message
    var isStreaming: Bool = false
    var onCopy: () -> Void
    var onDelete: () -> Void
    var onRegenerate: (() -> Void)?
    var onEdit: (() -> Void)?

    private var isUser: Bool { message.role == .user }

    var body: some View {
        HStack {
            if isUser { Spacer(minLength: 48) }

            VStack(alignment: isUser ? .trailing : .leading, spacing: 4) {
                MarkdownMessageText(content: message.content, isUser: isUser)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(bubbleBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                statusFooter
            }

            if !isUser { Spacer(minLength: 48) }
        }
        .contextMenu { contextMenuItems }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(isUser ? String(localized: "You") : String(localized: "Assistant")): \(message.content)"
        )
    }

    @ViewBuilder
    private var bubbleBackground: some View {
        if isUser {
            Color.accentColor
        } else {
            Color(.secondarySystemBackground)
        }
    }

    @ViewBuilder
    private var statusFooter: some View {
        switch message.status {
        case .queued:
            Label("Queued — waiting for connection", systemImage: "clock.arrow.circlepath")
                .font(.caption2)
                .foregroundStyle(.secondary)
        case .failed:
            Label("Failed to send", systemImage: "exclamationmark.circle")
                .font(.caption2)
                .foregroundStyle(.red)
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var contextMenuItems: some View {
        if !isStreaming {
            Button {
                onCopy()
            } label: {
                Label("Copy", systemImage: "doc.on.doc")
            }
            ShareLink(item: message.content) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            if let onEdit {
                Button {
                    onEdit()
                } label: {
                    Label("Edit & Resend", systemImage: "pencil")
                }
            }
            if let onRegenerate {
                Button {
                    onRegenerate()
                } label: {
                    Label("Regenerate", systemImage: "arrow.clockwise")
                }
            }
            Divider()
            Button(role: .destructive) {
                onDelete()
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}

/// Renders message content: markdown text interleaved with syntax-highlighted
/// code blocks. Parsing is deliberately lightweight — fenced blocks split out,
/// the rest goes through Foundation's markdown-to-AttributedString.
struct MarkdownMessageText: View {
    let content: String
    let isUser: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(MarkdownSegment.parse(content).enumerated()), id: \.offset) { _, segment in
                switch segment {
                case .text(let text):
                    Text(attributed(text))
                        .textSelection(.enabled)
                        .foregroundStyle(isUser ? .white : Color.primary)
                case .code(let code, let language):
                    CodeBlockView(code: code, language: language)
                }
            }
        }
    }

    private func attributed(_ text: String) -> AttributedString {
        (try? AttributedString(
            markdown: text,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace
            )
        )) ?? AttributedString(text)
    }
}

/// Splits markdown into plain segments and fenced code blocks.
enum MarkdownSegment: Equatable {
    case text(String)
    case code(String, language: String?)

    static func parse(_ content: String) -> [MarkdownSegment] {
        var segments: [MarkdownSegment] = []
        var textBuffer: [String] = []
        var codeBuffer: [String] = []
        var inCode = false
        var language: String?

        func flushText() {
            let text = textBuffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { segments.append(.text(text)) }
            textBuffer = []
        }

        for line in content.components(separatedBy: "\n") {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                if inCode {
                    segments.append(.code(codeBuffer.joined(separator: "\n"), language: language))
                    codeBuffer = []
                    inCode = false
                } else {
                    flushText()
                    let spec = line.trimmingCharacters(in: .whitespaces).dropFirst(3)
                    language = spec.isEmpty ? nil : String(spec)
                    inCode = true
                }
                continue
            }
            if inCode {
                codeBuffer.append(line)
            } else {
                textBuffer.append(line)
            }
        }
        // Unterminated fence (mid-stream): render what we have as code.
        if inCode {
            segments.append(.code(codeBuffer.joined(separator: "\n"), language: language))
        } else {
            flushText()
        }
        return segments
    }
}

struct CodeBlockView: View {
    let code: String
    let language: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language ?? "code")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    UIPasteboard.general.string = code
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.caption)
                }
                .accessibilityLabel("Copy code")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color(.tertiarySystemBackground))

            ScrollView(.horizontal, showsIndicators: false) {
                Text(SyntaxHighlighter.highlight(code, language: language))
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
                    .padding(12)
            }
        }
        .background(Color(.systemBackground).opacity(0.8))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color(.separator), lineWidth: 0.5)
        )
    }
}
