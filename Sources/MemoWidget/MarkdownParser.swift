import Foundation
import SwiftUI

enum MemoLineKind {
    case blank
    case divider
    case heading(level: Int, text: String)
    case checkbox(checked: Bool, indent: Int, text: String)
    case bullet(indent: Int, text: String)
    case paragraph(text: String)
}

struct MemoLine: Identifiable {
    let id: Int
    let kind: MemoLineKind
}

enum MarkdownParser {
    static func parse(_ markdown: String) -> [MemoLine] {
        let rawLines = markdown.components(separatedBy: "\n")
        return rawLines.enumerated().map { index, raw in
            MemoLine(id: index, kind: classify(raw))
        }
    }

    private static func classify(_ line: String) -> MemoLineKind {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            return .blank
        }
        if trimmed == "---" || trimmed == "***" || trimmed == "___" {
            return .divider
        }

        if let heading = parseHeading(trimmed) {
            return heading
        }

        let indent = leadingIndentLevel(line)
        let afterIndent = line.drop(while: { $0 == "\t" || $0 == " " })

        if afterIndent.hasPrefix("- [ ] ") {
            return .checkbox(checked: false, indent: indent, text: String(afterIndent.dropFirst(6)))
        }
        if afterIndent.hasPrefix("- [x] ") || afterIndent.hasPrefix("- [X] ") {
            return .checkbox(checked: true, indent: indent, text: String(afterIndent.dropFirst(6)))
        }
        if afterIndent.hasPrefix("- ") || afterIndent.hasPrefix("* ") {
            return .bullet(indent: indent, text: String(afterIndent.dropFirst(2)))
        }

        return .paragraph(text: line)
    }

    private static func parseHeading(_ trimmed: String) -> MemoLineKind? {
        var level = 0
        for ch in trimmed {
            if ch == "#" {
                level += 1
            } else {
                break
            }
        }
        guard level >= 1 && level <= 6 else { return nil }
        let rest = trimmed.dropFirst(level)
        guard rest.first == " " else { return nil }
        return .heading(level: level, text: String(rest.dropFirst()))
    }

    private static func leadingIndentLevel(_ line: String) -> Int {
        var tabs = 0
        var spaces = 0
        for ch in line {
            if ch == "\t" {
                tabs += 1
            } else if ch == " " {
                spaces += 1
            } else {
                break
            }
        }
        return tabs + (spaces / 2)
    }

    static func inlineAttributedString(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        if let attributed = try? AttributedString(markdown: text, options: options) {
            return attributed
        }
        return AttributedString(text)
    }
}
