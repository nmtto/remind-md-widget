import SwiftUI
import AppKit

struct MemoTextView: NSViewRepresentable {
    @Binding var text: String
    @Binding var pendingCursorLocation: Int?
    var onCommit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        let textView = LiveMarkdownTextView()
        textView.delegate = context.coordinator
        textView.onEscape = onCommit
        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = false
        textView.allowsUndo = true
        textView.usesFindPanel = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false

        textView.drawsBackground = false
        textView.backgroundColor = .clear
        textView.textColor = LiveMarkdownStyler.textColor
        textView.insertionPointColor = LiveMarkdownStyler.textColor
        textView.font = LiveMarkdownStyler.bodyFont

        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = 4.5
        textView.defaultParagraphStyle = paragraphStyle
        textView.typingAttributes = [
            .font: LiveMarkdownStyler.bodyFont,
            .foregroundColor: LiveMarkdownStyler.textColor,
            .paragraphStyle: paragraphStyle
        ]

        textView.textContainerInset = NSSize(width: 10, height: 8)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.string = text
        LiveMarkdownStyler.applyStyling(to: textView)

        scrollView.documentView = textView

        DispatchQueue.main.async {
            textView.window?.makeFirstResponder(textView)
            if let loc = pendingCursorLocation {
                let maxLen = (textView.string as NSString).length
                let safeLoc = min(max(0, loc), maxLen)
                let range = NSRange(location: safeLoc, length: 0)
                textView.setSelectedRange(range)
                textView.scrollRangeToVisible(range)
                pendingCursorLocation = nil
            }
        }

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        if textView.string != text && !textView.hasMarkedText() {
            let selected = textView.selectedRanges
            textView.string = text
            LiveMarkdownStyler.applyStyling(to: textView)
            textView.selectedRanges = selected
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MemoTextView

        init(_ parent: MemoTextView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
            if !textView.hasMarkedText() {
                LiveMarkdownStyler.applyStyling(to: textView)
            }
        }
    }
}

enum LiveMarkdownStyler {
    static let textColor = NSColor(red: 28 / 255, green: 28 / 255, blue: 30 / 255, alpha: 1.0)
    static let secondaryColor = NSColor(red: 110 / 255, green: 110 / 255, blue: 115 / 255, alpha: 1.0)
    static let syntaxDimColor = NSColor(red: 155 / 255, green: 155 / 255, blue: 162 / 255, alpha: 1.0)
    static let accentColor = NSColor(red: 0 / 255, green: 122 / 255, blue: 255 / 255, alpha: 1.0)

    static let bodyFont = NSFont.systemFont(ofSize: 12.5, weight: .regular)
    static let boldBodyFont = NSFont.systemFont(ofSize: 12.5, weight: .bold)

    static func applyStyling(to textView: NSTextView) {
        guard let storage = textView.textStorage else { return }
        let fullString = storage.string as NSString
        let fullLength = fullString.length
        guard fullLength > 0 else { return }

        let selectedRanges = textView.selectedRanges

        let baseParagraph = NSMutableParagraphStyle()
        baseParagraph.lineSpacing = 4.5

        storage.beginEditing()
        storage.setAttributes([
            .font: bodyFont,
            .foregroundColor: textColor,
            .paragraphStyle: baseParagraph
        ], range: NSRange(location: 0, length: fullLength))

        var location = 0
        while location < fullLength {
            let lineRange = fullString.lineRange(for: NSRange(location: location, length: 0))
            let lineText = fullString.substring(with: lineRange)
            let trimmed = lineText.trimmingCharacters(in: .whitespacesAndNewlines)

            if trimmed.hasPrefix("#") {
                styleHeading(lineText: lineText, lineRange: lineRange, storage: storage, baseParagraph: baseParagraph)
            } else if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                storage.addAttribute(.foregroundColor, value: syntaxDimColor, range: lineRange)
            } else {
                styleListOrCheckbox(lineText: lineText, lineRange: lineRange, storage: storage)
                styleInlineBold(lineText: lineText, lineRange: lineRange, storage: storage)
            }

            location = NSMaxRange(lineRange)
        }

        storage.endEditing()
        textView.selectedRanges = selectedRanges
    }

    private static func styleHeading(
        lineText: String,
        lineRange: NSRange,
        storage: NSTextStorage,
        baseParagraph: NSParagraphStyle
    ) {
        var hashes = 0
        for ch in lineText {
            if ch == "#" { hashes += 1 } else { break }
        }
        guard hashes >= 1, hashes <= 6 else { return }
        let afterHashes = lineText.dropFirst(hashes)
        guard afterHashes.first == " " else { return }

        let size: CGFloat = switch hashes {
        case 1: 16
        case 2: 15
        case 3: 14
        default: 13
        }
        let headingFont = NSFont.systemFont(ofSize: size, weight: .bold)
        storage.addAttributes([
            .font: headingFont,
            .foregroundColor: textColor,
            .paragraphStyle: baseParagraph
        ], range: lineRange)

        let prefixLen = min(hashes + 1, lineRange.length)
        storage.addAttributes([
            .foregroundColor: syntaxDimColor,
            .font: NSFont.systemFont(ofSize: 11, weight: .regular)
        ], range: NSRange(location: lineRange.location, length: prefixLen))
    }

    private static func styleListOrCheckbox(
        lineText: String,
        lineRange: NSRange,
        storage: NSTextStorage
    ) {
        let nsLine = lineText as NSString
        if let match = try? NSRegularExpression(pattern: #"^[\t ]*- \[( |x|X)\] "#)
            .firstMatch(in: lineText, range: NSRange(location: 0, length: nsLine.length)) {
            let prefixRange = NSRange(location: lineRange.location + match.range.location, length: match.range.length)
            let isChecked = nsLine.substring(with: match.range(at: 1)).lowercased() == "x"

            storage.addAttribute(.foregroundColor, value: isChecked ? accentColor : syntaxDimColor, range: prefixRange)

            let contentStart = NSMaxRange(prefixRange)
            let contentLen = NSMaxRange(lineRange) - contentStart
            if contentLen > 0 && isChecked {
                let contentRange = NSRange(location: contentStart, length: contentLen)
                storage.addAttributes([
                    .foregroundColor: secondaryColor,
                    .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                    .strikethroughColor: secondaryColor
                ], range: contentRange)
            }
        } else if let match = try? NSRegularExpression(pattern: #"^[\t ]*[-*] "#)
            .firstMatch(in: lineText, range: NSRange(location: 0, length: nsLine.length)) {
            let prefixRange = NSRange(location: lineRange.location + match.range.location, length: match.range.length)
            storage.addAttribute(.foregroundColor, value: secondaryColor, range: prefixRange)
        }
    }

    private static func styleInlineBold(
        lineText: String,
        lineRange: NSRange,
        storage: NSTextStorage
    ) {
        guard let regex = try? NSRegularExpression(pattern: #"\*\*(.+?)\*\*"#) else { return }
        let nsLine = lineText as NSString
        let matches = regex.matches(in: lineText, range: NSRange(location: 0, length: nsLine.length))
        for m in matches {
            let fullRange = NSRange(location: lineRange.location + m.range.location, length: m.range.length)
            let innerRange = NSRange(location: lineRange.location + m.range(at: 1).location, length: m.range(at: 1).length)
            storage.addAttribute(.foregroundColor, value: syntaxDimColor, range: fullRange)
            storage.addAttributes([
                .font: boldBodyFont,
                .foregroundColor: textColor
            ], range: innerRange)
        }
    }
}

final class LiveMarkdownTextView: NSTextView {
    var onEscape: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }

    override func insertNewline(_ sender: Any?) {
        guard !hasMarkedText() else {
            super.insertNewline(sender)
            return
        }

        let nsText = string as NSString
        let cursor = selectedRange().location
        let lineRange = nsText.lineRange(for: NSRange(location: cursor, length: 0))
        let lineText = nsText.substring(with: lineRange).replacingOccurrences(of: "\n", with: "")

        if let regex = try? NSRegularExpression(pattern: #"^([\t ]*)- \[(?: |x|X)\] (.*)$"#),
           let match = regex.firstMatch(in: lineText, range: NSRange(location: 0, length: (lineText as NSString).length)) {
            let nsLine = lineText as NSString
            let indent = nsLine.substring(with: match.range(at: 1))
            let body = nsLine.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespaces)

            if body.isEmpty {
                // Empty checkbox line: clear it on Enter
                let replaceRange = NSRange(location: lineRange.location, length: (lineText as NSString).length)
                if shouldChangeText(in: replaceRange, replacementString: "") {
                    replaceCharacters(in: replaceRange, with: "")
                    didChangeText()
                }
            } else {
                super.insertNewline(sender)
                insertText("\(indent)- [ ] ", replacementRange: NSRange(location: NSNotFound, length: 0))
            }
            return
        }

        super.insertNewline(sender)
    }
}
