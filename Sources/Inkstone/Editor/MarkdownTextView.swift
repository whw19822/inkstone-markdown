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
    let documentID: UUID
    @Binding var text: String
    let fontSize: CGFloat
    let typeface: EditorTypeface
    let lineHeight: CGFloat
    let spellCheck: Bool
    let showLineNumbers: Bool
    let mode: EditorLayout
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
        textView.drawsBackground = true
        textView.backgroundColor = .textBackgroundColor
        textView.textContainerInset = NSSize(width: 34, height: 42)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.string = text
        textView.usesLiveEditing = mode == .live
        scrollView.documentView = textView
        context.coordinator.textView = textView
        context.coordinator.scrollView = scrollView
        textView.onToggleTask = { [weak coordinator = context.coordinator] task in
            coordinator?.toggle(task)
        }

        let ruler = LineNumberRulerView(textView: textView)
        scrollView.verticalRulerView = ruler
        scrollView.hasVerticalRuler = showLineNumbers && mode == .source
        scrollView.rulersVisible = showLineNumbers && mode == .source
        context.coordinator.ruler = ruler

        context.coordinator.updateConfiguration(force: true)
        context.coordinator.scheduleHighlight(delay: 0)
        context.coordinator.scheduleMetrics()
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.updateParent(self)
        guard let textView = scrollView.documentView as? EditorTextView else { return }
        context.coordinator.replaceTextFromModelIfNeeded(text)
        textView.usesLiveEditing = mode == .live
        textView.isContinuousSpellCheckingEnabled = spellCheck
        scrollView.hasVerticalRuler = showLineNumbers && mode == .source
        scrollView.rulersVisible = showLineNumbers && mode == .source
        context.coordinator.updateConfiguration()
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MarkdownTextView
        weak var textView: EditorTextView?
        weak var scrollView: NSScrollView?
        weak var ruler: LineNumberRulerView?
        private var formatObserver: NSObjectProtocol?
        private var headingObserver: NSObjectProtocol?
        private var modelSyncWorkItem: DispatchWorkItem?
        private var metricsWorkItem: DispatchWorkItem?
        private var highlightWorkItem: DispatchWorkItem?
        private var isReplacingTextFromModel = false
        private var lastConfiguration: Configuration?
        private var lastMetrics: CursorMetrics?
        private var presentationSource: String?
        private var presentationSnapshot: MarkdownPresentationSnapshot?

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
            headingObserver = NotificationCenter.default.addObserver(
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
            if let headingObserver { NotificationCenter.default.removeObserver(headingObserver) }
        }

        func updateParent(_ parent: MarkdownTextView) {
            if self.parent.documentID != parent.documentID {
                presentationSource = nil
                presentationSnapshot = nil
            }
            let modeChanged = self.parent.mode != parent.mode
            self.parent = parent
            if modeChanged {
                scheduleHighlight(delay: 0)
            }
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
            presentationSource = nil
            presentationSnapshot = nil
            scheduleModelSync()
            scheduleHighlight()
            ruler?.needsDisplay = true
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !isReplacingTextFromModel, textView?.hasMarkedText() != true else { return }
            scheduleMetrics()
            if parent.mode == .live {
                scheduleHighlight(delay: 0.012)
            }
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
            guard let textView, !textView.hasMarkedText() else { return }
            let source = textView.string

            if parent.mode == .source {
                let item = DispatchWorkItem { [weak self] in
                    guard let self, let textView = self.textView, !textView.hasMarkedText() else { return }
                    self.resetPresentation(in: textView)
                    SyntaxHighlighter.apply(to: textView, appearance: textView.effectiveAppearance)
                    self.ruler?.needsDisplay = true
                }
                highlightWorkItem = item
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
                return
            }

            if presentationSource == source, let presentationSnapshot {
                let item = DispatchWorkItem { [weak self] in
                    self?.apply(presentationSnapshot)
                }
                highlightWorkItem = item
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
                return
            }

            let item = DispatchWorkItem { [weak self] in
                let snapshot = MarkdownPresentationParser.parse(source)
                DispatchQueue.main.async { [weak self] in
                    guard let self,
                          let textView = self.textView,
                          !textView.hasMarkedText(),
                          textView.string == source,
                          self.parent.mode == .live else { return }
                    self.presentationSource = source
                    self.presentationSnapshot = snapshot
                    self.apply(snapshot)
                }
            }
            highlightWorkItem = item
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay, execute: item)
        }

        private func apply(_ snapshot: MarkdownPresentationSnapshot) {
            guard let textView, !textView.hasMarkedText(), textView.string == snapshot.source else { return }
            LiveMarkdownStyler.apply(
                snapshot,
                to: textView,
                selection: textView.selectedRange(),
                fontSize: parent.fontSize,
                typeface: parent.typeface,
                lineHeight: parent.lineHeight,
                baseURL: parent.baseURL
            )
            ruler?.needsDisplay = true
        }

        private func resetPresentation(in textView: EditorTextView) {
            textView.presentationDecorations = []
            textView.presentationTasks = []
            textView.backgroundColor = .textBackgroundColor
            textView.enclosingScrollView?.backgroundColor = .textBackgroundColor
            guard let storage = textView.textStorage else { return }
            let range = NSRange(location: 0, length: storage.length)
            guard range.length > 0 else { return }
            textView.layoutManager?.removeTemporaryAttribute(.foregroundColor, forCharacterRange: range)
            textView.layoutManager?.removeTemporaryAttribute(.backgroundColor, forCharacterRange: range)
            textView.layoutManager?.removeTemporaryAttribute(.underlineStyle, forCharacterRange: range)
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineHeightMultiple = parent.lineHeight
            paragraph.paragraphSpacing = parent.fontSize * 0.24
            storage.setAttributes([
                .font: parent.typeface.font(size: parent.fontSize),
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: paragraph
            ], range: range)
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

        func toggle(_ task: MarkdownTaskItem) {
            guard let textView,
                  parent.mode == .live,
                  !textView.hasMarkedText(),
                  task.stateRange.location != NSNotFound,
                  NSMaxRange(task.stateRange) <= (textView.string as NSString).length else { return }
            let replacement = task.isChecked ? " " : "x"
            guard textView.shouldChangeText(in: task.stateRange, replacementString: replacement) else { return }
            let selection = textView.selectedRange()
            textView.textStorage?.replaceCharacters(in: task.stateRange, with: replacement)
            textView.didChangeText()
            textView.setSelectedRange(selection)
            presentationSource = nil
            presentationSnapshot = nil
            scheduleHighlight(delay: 0)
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
    var usesLiveEditing = false {
        didSet {
            guard oldValue != usesLiveEditing else { return }
            needsLayout = true
            updateReadingGeometry()
        }
    }
    var presentationDecorations: [MarkdownBlockDecoration] = [] {
        didSet { needsDisplay = true }
    }
    var presentationTasks: [MarkdownTaskItem] = []
    var onToggleTask: ((MarkdownTaskItem) -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        enclosingScrollView?.backgroundColor = backgroundColor
        updateReadingGeometry()
    }

    override func layout() {
        updateReadingGeometry()
        super.layout()
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        drawPresentationDecorations(in: rect)
    }

    override func mouseDown(with event: NSEvent) {
        if usesLiveEditing,
           let characterIndex = characterIndex(at: event),
           let task = presentationTasks.first(where: { NSLocationInRange(characterIndex, $0.markerRange) }) {
            onToggleTask?(task)
            return
        }
        super.mouseDown(with: event)
    }

    override func insertNewline(_ sender: Any?) {
        guard usesLiveEditing,
              !hasMarkedText(),
              selectedRange().length == 0,
              let continuation = currentLineContinuation(),
              continuation.isAtLineEnd else {
            super.insertNewline(sender)
            return
        }

        if continuation.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let range = NSRange(location: continuation.lineRange.location, length: continuation.prefixLength)
            guard shouldChangeText(in: range, replacementString: "") else { return }
            textStorage?.replaceCharacters(in: range, with: "")
            didChangeText()
            setSelectedRange(NSRange(location: continuation.lineRange.location, length: 0))
            return
        }

        insertText("\n\(continuation.nextPrefix)", replacementRange: selectedRange())
    }

    override func deleteBackward(_ sender: Any?) {
        guard usesLiveEditing,
              !hasMarkedText(),
              selectedRange().length == 0,
              let continuation = currentLineContinuation(),
              continuation.content.isEmpty,
              selectedRange().location == continuation.lineRange.location + continuation.prefixLength else {
            super.deleteBackward(sender)
            return
        }
        let range = NSRange(location: continuation.lineRange.location, length: continuation.prefixLength)
        guard shouldChangeText(in: range, replacementString: "") else { return }
        textStorage?.replaceCharacters(in: range, with: "")
        didChangeText()
        setSelectedRange(NSRange(location: continuation.lineRange.location, length: 0))
    }

    override func paste(_ sender: Any?) {
        if let value = NSPasteboard.general.string(forType: .string) {
            insertText(value, replacementRange: selectedRange())
        } else {
            super.paste(sender)
        }
    }

    private struct LineContinuation {
        let lineRange: NSRange
        let prefixLength: Int
        let content: String
        let nextPrefix: String
        let isAtLineEnd: Bool
    }

    private func currentLineContinuation() -> LineContinuation? {
        let nsText = string as NSString
        let caret = min(selectedRange().location, nsText.length)
        let lineRange = nsText.lineRange(for: NSRange(location: caret, length: 0))
        let contentEnd = lineRange.length > 0 && nsText.substring(with: lineRange).hasSuffix("\n")
            ? NSMaxRange(lineRange) - 1
            : NSMaxRange(lineRange)
        let beforeRange = NSRange(location: lineRange.location, length: max(0, caret - lineRange.location))
        let before = nsText.substring(with: beforeRange)

        if let match = match(#"^(\s*[-+*]\s+\[[ xX]\]\s+)(.*)$"#, in: before) {
            let prefix = (before as NSString).substring(with: match.range(at: 1))
            let content = (before as NSString).substring(with: match.range(at: 2))
            return LineContinuation(
                lineRange: lineRange,
                prefixLength: (prefix as NSString).length,
                content: content,
                nextPrefix: prefix.replacingOccurrences(of: #"\[[xX]\]"#, with: "[ ]", options: .regularExpression),
                isAtLineEnd: caret == contentEnd
            )
        }
        if let match = match(#"^(\s*[-+*]\s+)(.*)$"#, in: before) {
            let prefix = (before as NSString).substring(with: match.range(at: 1))
            return LineContinuation(
                lineRange: lineRange,
                prefixLength: (prefix as NSString).length,
                content: (before as NSString).substring(with: match.range(at: 2)),
                nextPrefix: prefix,
                isAtLineEnd: caret == contentEnd
            )
        }
        if let match = match(#"^(\s*)(\d+)([.)]\s+)(.*)$"#, in: before) {
            let indent = (before as NSString).substring(with: match.range(at: 1))
            let number = Int((before as NSString).substring(with: match.range(at: 2))) ?? 1
            let separator = (before as NSString).substring(with: match.range(at: 3))
            let prefixLength = match.range(at: 4).location
            return LineContinuation(
                lineRange: lineRange,
                prefixLength: prefixLength,
                content: (before as NSString).substring(with: match.range(at: 4)),
                nextPrefix: "\(indent)\(number + 1)\(separator)",
                isAtLineEnd: caret == contentEnd
            )
        }
        if let match = match(#"^(\s*>\s?)(.*)$"#, in: before) {
            let prefix = (before as NSString).substring(with: match.range(at: 1))
            return LineContinuation(
                lineRange: lineRange,
                prefixLength: (prefix as NSString).length,
                content: (before as NSString).substring(with: match.range(at: 2)),
                nextPrefix: prefix,
                isAtLineEnd: caret == contentEnd
            )
        }
        return nil
    }

    private func match(_ pattern: String, in value: String) -> NSTextCheckingResult? {
        try? NSRegularExpression(pattern: pattern).firstMatch(
            in: value,
            range: NSRange(location: 0, length: (value as NSString).length)
        )
    }

    private func characterIndex(at event: NSEvent) -> Int? {
        guard let layoutManager, let textContainer, layoutManager.numberOfGlyphs > 0 else { return nil }
        let point = convert(event.locationInWindow, from: nil)
        let containerPoint = NSPoint(
            x: point.x - textContainerOrigin.x,
            y: point.y - textContainerOrigin.y
        )
        var fraction: CGFloat = 0
        let glyphIndex = layoutManager.glyphIndex(
            for: containerPoint,
            in: textContainer,
            fractionOfDistanceThroughGlyph: &fraction
        )
        guard glyphIndex < layoutManager.numberOfGlyphs else { return nil }
        return layoutManager.characterIndexForGlyph(at: glyphIndex)
    }

    private func drawPresentationDecorations(in dirtyRect: NSRect) {
        guard let layoutManager, let textContainer, layoutManager.numberOfGlyphs > 0 else { return }
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }

        for decoration in presentationDecorations {
            guard decoration.range.location != NSNotFound,
                  decoration.range.location < (string as NSString).length else { continue }
            let safeLength = min(decoration.range.length, (string as NSString).length - decoration.range.location)
            let characterRange = NSRange(location: decoration.range.location, length: max(1, safeLength))
            let glyphRange = layoutManager.glyphRange(forCharacterRange: characterRange, actualCharacterRange: nil)
            var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
            rect.origin.x += textContainerOrigin.x
            rect.origin.y += textContainerOrigin.y
            guard rect.intersects(dirtyRect.insetBy(dx: -24, dy: -24)) else { continue }

            switch decoration.kind {
            case let .heading(level):
                let lineY = rect.maxY + (level == 1 ? 5 : 3)
                NSColor.separatorColor.withAlphaComponent(0.72).setStroke()
                let line = NSBezierPath()
                line.lineWidth = 1
                line.move(to: NSPoint(x: textContainerOrigin.x + 3, y: lineY))
                line.line(to: NSPoint(x: bounds.width - textContainerOrigin.x - 3, y: lineY))
                line.stroke()

            case .inlineCode:
                let background = isDark
                    ? NSColor.white.withAlphaComponent(0.055)
                    : NSColor.black.withAlphaComponent(0.045)
                background.setFill()
                NSBezierPath(roundedRect: rect.insetBy(dx: -4, dy: -2), xRadius: 5, yRadius: 5).fill()
                NSColor.separatorColor.withAlphaComponent(0.62).setStroke()
                let border = NSBezierPath(roundedRect: rect.insetBy(dx: -4, dy: -2), xRadius: 5, yRadius: 5)
                border.lineWidth = 0.8
                border.stroke()

            case .code:
                let background = isDark
                    ? NSColor.white.withAlphaComponent(0.055)
                    : NSColor.black.withAlphaComponent(0.045)
                background.setFill()
                let blockRect = NSRect(
                    x: textContainerOrigin.x + 5,
                    y: rect.minY - 5,
                    width: max(40, bounds.width - textContainerOrigin.x * 2 - 10),
                    height: rect.height + 10
                )
                NSBezierPath(roundedRect: blockRect, xRadius: 8, yRadius: 8).fill()
                NSColor.separatorColor.withAlphaComponent(0.72).setStroke()
                let border = NSBezierPath(roundedRect: blockRect, xRadius: 8, yRadius: 8)
                border.lineWidth = 1
                border.stroke()

            case .quote:
                let quoteBackground = isDark
                    ? NSColor(calibratedRed: 0.157, green: 0.145, blue: 0.133, alpha: 1)
                    : NSColor(calibratedRed: 0.969, green: 0.949, blue: 0.925, alpha: 1)
                quoteBackground.setFill()
                let quoteRect = NSRect(
                    x: textContainerOrigin.x + 5,
                    y: rect.minY - 5,
                    width: max(40, bounds.width - textContainerOrigin.x * 2 - 10),
                    height: rect.height + 10
                )
                NSBezierPath(roundedRect: quoteRect, xRadius: 8, yRadius: 8).fill()
                NSColor.controlAccentColor.withAlphaComponent(0.72).setFill()
                NSBezierPath(roundedRect: NSRect(x: quoteRect.minX, y: quoteRect.minY, width: 3, height: quoteRect.height), xRadius: 1.5, yRadius: 1.5).fill()

            case .rule:
                NSColor.separatorColor.setStroke()
                let line = NSBezierPath()
                line.lineWidth = 1
                line.move(to: NSPoint(x: textContainerOrigin.x + 4, y: rect.midY))
                line.line(to: NSPoint(x: bounds.width - textContainerOrigin.x - 4, y: rect.midY))
                line.stroke()

            case .tableSource:
                NSColor.separatorColor.withAlphaComponent(0.65).setStroke()
                NSBezierPath(roundedRect: rect.insetBy(dx: -7, dy: -5), xRadius: 6, yRadius: 6).stroke()

            case .math:
                let background = isDark
                    ? NSColor.white.withAlphaComponent(0.04)
                    : NSColor.black.withAlphaComponent(0.035)
                background.setFill()
                NSBezierPath(roundedRect: rect.insetBy(dx: -8, dy: -6), xRadius: 7, yRadius: 7).fill()

            case .frontMatter:
                NSColor.secondaryLabelColor.withAlphaComponent(0.32).setStroke()
                let path = NSBezierPath(roundedRect: rect.insetBy(dx: -8, dy: -5), xRadius: 6, yRadius: 6)
                path.lineWidth = 1
                path.stroke()

            case .bullet:
                let side = min(6, max(4, rect.height * 0.3))
                NSColor.secondaryLabelColor.setFill()
                NSBezierPath(ovalIn: NSRect(
                    x: rect.minX + 5,
                    y: rect.midY - side * 0.5,
                    width: side,
                    height: side
                )).fill()

            case let .task(isChecked):
                let side = min(17, max(13, rect.height * 0.72))
                let checkboxRect = NSRect(
                    x: rect.minX + 1,
                    y: rect.midY - side * 0.5,
                    width: side,
                    height: side
                )
                let box = NSBezierPath(roundedRect: checkboxRect, xRadius: 3, yRadius: 3)
                box.lineWidth = 1.35
                if isChecked {
                    NSColor.controlAccentColor.setFill()
                    box.fill()
                    NSColor.white.setStroke()
                    let check = NSBezierPath()
                    check.lineWidth = 1.7
                    check.lineCapStyle = .round
                    check.lineJoinStyle = .round
                    check.move(to: NSPoint(x: checkboxRect.minX + side * 0.24, y: checkboxRect.midY))
                    check.line(to: NSPoint(x: checkboxRect.minX + side * 0.43, y: checkboxRect.maxY - side * 0.25))
                    check.line(to: NSPoint(x: checkboxRect.maxX - side * 0.2, y: checkboxRect.minY + side * 0.27))
                    check.stroke()
                } else {
                    NSColor.secondaryLabelColor.setStroke()
                    box.stroke()
                }

            case let .renderedBlock(block):
                let contentWidth = max(0, bounds.width - textContainerOrigin.x * 2)
                let x = textContainerOrigin.x + max(0, (contentWidth - block.size.width) * 0.5)
                let y = rect.minY + max(5, (rect.height - block.size.height) * 0.5)
                block.image.draw(
                    in: NSRect(origin: NSPoint(x: x, y: y), size: block.size),
                    from: NSRect(origin: .zero, size: block.image.size),
                    operation: .sourceOver,
                    fraction: 1,
                    respectFlipped: true,
                    hints: [.interpolation: NSImageInterpolation.high]
                )
            }
        }
    }

    private func updateReadingGeometry() {
        let horizontalInset: CGFloat
        let verticalInset: CGFloat
        if usesLiveEditing {
            horizontalInset = max(36, (bounds.width - 800) * 0.5)
            verticalInset = 58
        } else {
            horizontalInset = 34
            verticalInset = 42
        }
        let desired = NSSize(width: horizontalInset, height: verticalInset)
        if textContainerInset != desired {
            textContainerInset = desired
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
