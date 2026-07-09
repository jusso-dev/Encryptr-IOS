import SwiftUI

/// Regex-based syntax highlighting. Intentionally small: keywords, strings,
/// comments, and numbers cover the vast majority of visual value in chat
/// transcripts without pulling in a highlighting dependency.
enum SyntaxHighlighter {
    private static let keywords: Set<String> = [
        // Swift
        "func", "let", "var", "if", "else", "guard", "return", "struct",
        "class", "enum", "protocol", "extension", "import", "for", "while",
        "in", "switch", "case", "default", "throws", "throw", "try", "await",
        "async", "actor", "init", "self", "nil", "true", "false", "private",
        "public", "internal", "static", "some", "any",
        // Common in other languages
        "def", "const", "function", "elif", "lambda", "None", "True", "False",
        "null", "undefined", "new", "this", "typeof", "interface", "type",
        "void", "int", "string", "bool", "match", "fn", "impl", "pub", "use",
    ]

    static func highlight(_ code: String, language: String?) -> AttributedString {
        var result = AttributedString(code)
        result.foregroundColor = .primary

        applyPattern(#"//[^\n]*|#[^\n]*"#, to: &result, in: code, color: .secondary)
        applyPattern(#""(?:[^"\\\n]|\\.)*""#, to: &result, in: code, color: .red)
        applyPattern(#"\b\d+(?:\.\d+)?\b"#, to: &result, in: code, color: .orange)
        applyKeywords(to: &result, in: code)
        return result
    }

    private static func applyKeywords(to attributed: inout AttributedString, in code: String) {
        let pattern = #"\b[a-zA-Z_][a-zA-Z0-9_]*\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
        let ns = code as NSString
        for match in regex.matches(in: code, range: NSRange(location: 0, length: ns.length)) {
            let word = ns.substring(with: match.range)
            guard keywords.contains(word),
                  let range = Range(match.range, in: code),
                  let attrRange = attributed.range(from: range, in: code)
            else { continue }
            attributed[attrRange].foregroundColor = .purple
            attributed[attrRange].font = .callout.monospaced().bold()
        }
    }

    private static func applyPattern(
        _ pattern: String,
        to attributed: inout AttributedString,
        in code: String,
        color: Color
    ) {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
        let ns = code as NSString
        for match in regex.matches(in: code, range: NSRange(location: 0, length: ns.length)) {
            guard let range = Range(match.range, in: code),
                  let attrRange = attributed.range(from: range, in: code)
            else { continue }
            attributed[attrRange].foregroundColor = color
        }
    }
}

private extension AttributedString {
    /// Maps a String range into this AttributedString (which was built from
    /// that same string, so offsets line up 1:1).
    func range(from stringRange: Range<String.Index>, in source: String) -> Range<AttributedString.Index>? {
        let start = source.distance(from: source.startIndex, to: stringRange.lowerBound)
        let length = source.distance(from: stringRange.lowerBound, to: stringRange.upperBound)
        guard let lower = index(startIndex, offsetByCharacters: start, limitedBy: endIndex),
              let upper = index(lower, offsetByCharacters: length, limitedBy: endIndex)
        else { return nil }
        return lower..<upper
    }

    func index(
        _ index: AttributedString.Index,
        offsetByCharacters offset: Int,
        limitedBy limit: AttributedString.Index
    ) -> AttributedString.Index? {
        var result = index
        for _ in 0..<offset {
            guard result < limit else { return nil }
            result = characters.index(after: result)
        }
        return result
    }
}
