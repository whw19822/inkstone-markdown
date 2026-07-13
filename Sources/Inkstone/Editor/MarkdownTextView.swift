import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum MarkdownFormatCommand: String {
    case bold
    case italic
    case inlineCode
    case strikethrough
    case heading1
    case heading2
    case heading3
    case quote
    case bulletList
    case numberedList
    case taskList
    case link
    case image
    case codeBlock
    case horizontalRule
}

extension Notification.Name {
    static let markdownFormat = Notification.Name("Inkstone.markdownFormat")
    static let previewScrollToHeading = Notification.Name("Inkstone.previewScrollToHeading")
}

struct MarkdownTextView: NSViewRepresentable {
    @Binding var text: String
    let fontSize: CGFloat
    let typeface: EditorTypeface
    let lineHeight: CGFloat
    let spellCheck: Bool
    let showLineNumbers: Bool
    let baseURL: URL?
    let onMetricsChange: (CursorMetrics) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        let textView = EditorTextView(frame: .zero)
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = spellCheck
        textView.usesFindPanel = true
        textView.usesFontPanel = false
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 34, height: 42)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.string = text
        scrollView.documentView = textView
        context.coordinator.textView = textView

        let ruler = LineNumberRulerView(textView: textView)
        scrollView.verticalRulerView = ruler
        scrollView.hasVerticalRuler = showLineNumbers
        scrollView.rulersVisible = showLineNumbers
        context.coordinator.ruler = ruler

        context.coordinator.updateConfiguration(force: true)
        context.coordinator.scheduleHighlight(delay: 0)
        context.coordinator.scheduleMetrics()
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? EditorTextView else { return }
        context.coordinator.replaceTextFromModelIfNeeded(text)
        textView.isContinuousSpellCheckingEnabled = spellCheck
        scrollView.hasVerticalRuler = showLineNumbers
        scrollView.rulersVisible = showLineNumbers
        context.coordinator.updateConfiguration()
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MarkdownTextView
        weak var textView: EditorTextView?
        weak var ruler: LineNumberRulerView?
        private var formatObserver: NSObjectProtocol?
        private var scrollObserver: NSObjectProtocol?
        private var modelSyncWorkItem: DispatchWorkItem?
        private var metricsWorkItem: DispatchWorkItem?
        private var highlightWorkItem: DispatchWorkItem?
        private var isReplacingTextFromModel = false
        private var lastConfiguration: Configuration?
        private var lastMetrics: CursorMetrics?

        private struct Configuration: Equatable {
            let fontSize: CGFloat
            let typeface: EditorTypeface
            let lineHeight: CGFloat
            let appearanceName: String
        }

        init(parent: MarkdownTextView) {
            self.parent = parent
            super.init()
            formatObserver = NotificationCenter.default.addObserver(
                forName: .markdownFormat,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                guard let command = notification.object as? MarkdownFormatCommand else { return }
                self?.apply(command)
            }
            scrollObserver = NotificationCenter.default.addObserver(
                forName: .previewScrollToHeading,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                guard let range = notification.userInfo?["range"] as? NSRange else { return }
                self?.scrollTo(range: range)
            }
        }

        deinit {
            modelSyncWorkItem?.cancel()
            metricsWorkItem?.cancel()
            highlightWorkItem?.cancel()
            if let formatObserver { NotificationCenter.default.removeObserver(formatObserver) }
            if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
        }

        func textDidChange(_ notification: Notification) {
            guard !isReplacingTextFromModel else { return }
            guard textView?.hasMarkedText() != true else {
                modelSyncWorkItem?.cancel()
                metricsWorkItem?.cancel()
                highlightWorkItem?.cancel()
                ruler?.needsDisplay = true
                return
            }
            scheduleModelSync()
            scheduleHighlight()
            ruler?.needsDisplay = true
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !isReplacingTextFromModel, textView?.hasMarkedText() != true else { return }
            scheduleMetrics()
        }

        func replaceTextFromModelIfNeeded(_ text: String) {
            guard let textView,
                  !textView.hasMarkedText(),
                  textView.string != text else { return }
            isReplacingTextFromModel = true
            let selection = textView.selectedRange()
            textView.string = text
            let safeLocation = min(selection.location, (text as NSString).length)
            textView.setSelectedRange(NSRange(location: safeLocation, length: 0))
            isReplacingTextFromModel = false
            scheduleHighlight(delay: 0)
            scheduleMetrics()
        }

        func updateConfiguration(force: Bool = false) {
            guard let textView else { return }
            guard !textView.hasMarkedText() else {
                lastConfiguration = nil
                return
            }
            let configuration = Configuration(
                fontSize: parent.fontSize,
                typeface: parent.typeface,
                lineHeight: parent.lineHeight,
                appearanceName: textView.effectiveAppearance.name.rawValue
            )
            guard force || configuration != lastConfiguration else { return }
            lastConfiguration = configuration

            let baseFont = parent.typeface.font(size: parent.fontSize)
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineHeightMultiple = parent.lineHeight
            paragraph.paragraphSpacing = parent.fontSize * 0.24
            textView.font = baseFont
            textView.textColor = .labelColor
            textView.defaultParagraphStyle = paragraph
            textView.typingAttributes = [
                .font: baseFont,
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: paragraph
            ]
            if let storage = textView.textStorage, storage.length > 0 {
                storage.addAttributes([
                    .font: baseFont,
                    .foregroundColor: NSColor.labelColor,
                    .paragraphStyle: paragraph
                ], range: NSRange(location: 0, length: storage.length))
            }
            textView.insertionPointColor = NSColor.controlAccentColor
            ruler?.font = NSFont.monospacedDigitSystemFont(ofSize: max(9, parent.fontSize - 5), weight: .regular)
            ruler?.needsDisplay = true
            scheduleHighlight(delay: 0)
        }

        func scheduleHighlight(delay: TimeInterval = 0.08) {
            highlightWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                guard let self,
                      let textView = self.textView,
                      !textView.hasMarkedText() else { return }
                SyntaxHighlighter.apply(
                    to: textView,
                    appearance: textView.effectiveAppearance
                )
                self.ruler?.needsDisplay = true
            }
            highlightWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        }

        func scheduleMetrics() {
            metricsWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                guard self?.textView?.hasMarkedText() != true else { return }
                self?.publishMetricsNow()
            }
            metricsWorkItem = item
            DispatchQueue.main.async(execute: item)
        }

        private func scheduleModelSync() {
            modelSyncWorkItem?.cancel()
            metricsWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                guard let self,
                      let textView = self.textView,
                      !textView.hasMarkedText() else { return }
                let value = textView.string
                if self.parent.text != value {
                    self.parent.text = value
                }
                self.publishMetricsNow()
            }
            modelSyncWorkItem = item
            DispatchQueue.main.async(execute: item)
        }

        private func publishMetricsNow() {
            guard let textView, !textView.hasMarkedText() else { return }
            let text = textView.string as NSString
            let selection = textView.selectedRange()
            let safeLocation = min(selection.location, text.length)
            let before = text.substring(to: safeLocation) as NSString
            let line = before.components(separatedBy: .newlines).count
            let lastNewline = before.range(of: "\n", options: .backwards)
            let column = lastNewline.location == NSNotFound ? safeLocation + 1 : safeLocation - NSMaxRange(lastNewline) + 1
            let metrics = CursorMetrics(
                line: line,
                column: column,
                words: textView.string.split { $0.isWhitespace || $0.isNewline }.count,
                characters: text.length,
                selectionLength: selection.length
            )
            guard metrics != lastMetrics else { return }
            lastMetrics = metrics
            parent.onMetricsChange(metrics)
        }

        private func apply(_ command: MarkdownFormatCommand) {
            guard let textView,
                  !textView.hasMarkedText(),
                  textView.window?.firstResponder === textView else { return }
            switch command {
            case .bold: wrap("**", "**", placeholder: "bold text")
            case .italic: wrap("*", "*", placeholder: "italic text")
            case .inlineCode: wrap("`", "`", placeholder: "code")
            case .strikethrough: wrap("~~", "~~", placeholder: "strikethrough")
            case .heading1: prefixLines("# ", removingHeading: true)
            case .heading2: prefixLines("## ", removingHeading: true)
            case .heading3: prefixLines("### ", removingHeading: true)
            case .quote: prefixLines("> ")
            case .bulletList: prefixLines("- ", numbered: false)
            case .numberedList: prefixLines("1. ", numbered: true)
            case .taskList: prefixLines("- [ ] ")
            case .link: wrap("[", "](https://)", placeholder: "link text")
            case .image: chooseImage()
            case .codeBlock: insertBlock("```\n", suffix: "\n```", placeholder: "code")
            case .horizontalRule: insertTextAtSelection("\n---\n")
            }
        }

        private func wrap(_ prefix: String, _ suffix: String, placeholder: String) {
            guard let textView else { return }
            let range = textView.selectedRange()
            let selected = range.length > 0 ? (textView.string as NSString).substring(with: range) : placeholder
            let replacement = prefix + selected + suffix
            guard textView.shouldChangeText(in: range, replacementString: replacement) else { return }
            textView.textStorage?.replaceCharacters(in: range, with: replacement)
            textView.didChangeText()
            let selectedLocation = range.location + (range.length > 0 ? 0 : (prefix as NSString).length)
            let selectedLength = range.length > 0 ? (replacement as NSString).length : (selected as NSString).length
            textView.setSelectedRange(NSRange(location: selectedLocation, length: selectedLength))
        }

        private func insertBlock(_ prefix: String, suffix: String, placeholder: String) {
            guard let textView else { return }
            let range = textView.selectedRange()
            let selected = range.length > 0 ? (textView.string as NSString).substring(with: range) : placeholder
            let replacement = prefix + selected + suffix
            guard textView.shouldChangeText(in: range, replacementString: replacement) else { return }
            textView.textStorage?.replaceCharacters(in: range, with: replacement)
            textView.didChangeText()
            textView.setSelectedRange(NSRange(location: range.location + (prefix as NSString).length, length: (selected as NSString).length))
        }

        private func prefixLines(_ prefix: String, removingHeading: Bool = false, numbered: Bool = false) {
            guard let textView else { return }
            let string = textView.string as NSString
            let selection = textView.selectedRange()
            let lineRange = string.lineRange(for: selection)
            let original = string.substring(with: lineRange)
            let endsWithNewline = original.hasSuffix("\n")
            var lines = original.components(separatedBy: .newlines)
            if endsWithNewline { lines.removeLast() }
            lines = lines.enumerated().map { index, line in
                var value = line
                if removingHeading {
                    value = value.replacingOccurrences(of: #"^\s*#{1,6}\s+"#, with: "", options: .regularExpression)
                }
                let actualPrefix = numbered ? "\(index + 1). " : prefix
                return actualPrefix + value
            }
            var replacement = lines.joined(separator: "\n")
            if endsWithNewline { replacement += "\n" }
            guard textView.shouldChangeText(in: lineRange, replacementString: replacement) else { return }
            textView.textStorage?.replaceCharacters(in: lineRange, with: replacement)
            textView.didChangeText()
            textView.setSelectedRange(NSRange(location: lineRange.location, length: (replacement as NSString).length))
        }

        private func insertTextAtSelection(_ value: String) {
            guard let textView else { return }
            let range = textView.selectedRange()
            guard textView.shouldChangeText(in: range, replacementString: value) else { return }
            textView.textStorage?.replaceCharacters(in: range, with: value)
            textView.didChangeText()
            textView.setSelectedRange(NSRange(location: range.location + (value as NSString).length, length: 0))
        }

        private func chooseImage() {
            let panel = NSOpenPanel()
            panel.title = "Insert Image"
            panel.prompt = "Insert"
            panel.allowedContentTypes = [.image]
            panel.canChooseDirectories = false
            panel.allowsMultipleSelection = false
            guard panel.runModal() == .OK, let sourceURL = panel.url else { return }

            let imageName = sourceURL.deletingPathExtension().lastPathComponent
            if let baseURL = parent.baseURL {
                let assetsURL = baseURL.appendingPathComponent("assets", isDirectory: true)
                do {
                    try FileManager.default.createDirectory(at: assetsURL, withIntermediateDirectories: true)
                    var destination = assetsURL.appendingPathComponent(sourceURL.lastPathComponent)
                    var suffix = 2
                    while FileManager.default.fileExists(atPath: destination.path) {
                        let stem = sourceURL.deletingPathExtension().lastPathComponent
                        destination = assetsURL.appendingPathComponent("\(stem)-\(suffix)").appendingPathExtension(sourceURL.pathExtension)
                        suffix += 1
                    }
                    try FileManager.default.copyItem(at: sourceURL, to: destination)
                    let relativePath = "assets/\(destination.lastPathComponent)"
                        .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "assets/\(destination.lastPathComponent)"
                    insertTextAtSelection("![\(imageName)](\(relativePath))")
                } catch {
                    NSSound.beep()
                }
            } else {
                insertTextAtSelection("![\(imageName)](\(sourceURL.absoluteString))")
            }
        }

        private func scrollTo(range: NSRange) {
            guard let textView else { return }
            textView.scrollRangeToVisible(range)
            textView.showFindIndicator(for: range)
            textView.window?.makeFirstResponder(textView)
            textView.setSelectedRange(NSRange(location: range.location, length: 0))
        }
    }
}

final class EditorTextView: NSTextView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        enclosingScrollView?.backgroundColor = .clear
    }

    override func paste(_ sender: Any?) {
        if let value = NSPasteboard.general.string(forType: .string) {
            insertText(value, replacementRange: selectedRange())
        } else {
            super.paste(sender)
        }
    }
}

final class LineNumberRulerView: NSRulerView {
    weak var textView: NSTextView?
    var font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)

    init(textView: NSTextView) {
        self.textView = textView
        super.init(scrollView: textView.enclosingScrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 42
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer,
              let scrollView = textView.enclosingScrollView else { return }

        let visibleRect = scrollView.contentView.bounds
        let glyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        let text = textView.string as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.tertiaryLabelColor
        ]
        var glyphIndex = glyphRange.location
        while glyphIndex < NSMaxRange(glyphRange) {
            let characterIndex = layoutManager.characterIndexForGlyph(at: glyphIndex)
            let lineRange = text.lineRange(for: NSRange(location: characterIndex, length: 0))
            let lineNumber = text.substring(to: lineRange.location).components(separatedBy: .newlines).count
            let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
            let y = lineRect.minY + textView.textContainerOrigin.y - visibleRect.minY
            let label = "\(lineNumber)" as NSString
            let size = label.size(withAttributes: attributes)
            label.draw(at: NSPoint(x: ruleThickness - size.width - 10, y: y + 1), withAttributes: attributes)
            glyphIndex = NSMaxRange(layoutManager.glyphRange(forCharacterRange: lineRange, actualCharacterRange: nil))
            if glyphIndex == 0 { break }
        }
    }
}
