import AppKit

struct MarkdownBlockDecoration: Equatable {
    enum Kind: Equatable {
        case code
        case quote
        case rule
        case tableSource
        case math
        case frontMatter
    }

    let kind: Kind
    let range: NSRange
}

enum LiveMarkdownStyler {
    static func apply(
        _ snapshot: MarkdownPresentationSnapshot,
        to textView: EditorTextView,
        selection: NSRange,
        fontSize: CGFloat,
        typeface: EditorTypeface,
        lineHeight: CGFloat,
        baseURL: URL?
    ) {
        guard let storage = textView.textStorage else { return }
        let fullRange = NSRange(location: 0, length: storage.length)
        guard fullRange.length == (snapshot.source as NSString).length else { return }
        textView.layoutManager?.removeTemporaryAttribute(.foregroundColor, forCharacterRange: fullRange)
        textView.layoutManager?.removeTemporaryAttribute(.backgroundColor, forCharacterRange: fullRange)
        textView.layoutManager?.removeTemporaryAttribute(.underlineStyle, forCharacterRange: fullRange)

        let isDark = textView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let baseFont = typeface.font(size: fontSize)
        let baseParagraph = paragraphStyle(fontSize: fontSize, lineHeight: lineHeight)
        let textColor = NSColor.labelColor
        let markerColor = NSColor.secondaryLabelColor
        let accent = NSColor.controlAccentColor
        let softBackground = isDark
            ? NSColor.white.withAlphaComponent(0.055)
            : NSColor.black.withAlphaComponent(0.045)
        let codeColor = isDark
            ? NSColor(calibratedRed: 0.89, green: 0.72, blue: 0.56, alpha: 1)
            : NSColor(calibratedRed: 0.48, green: 0.25, blue: 0.13, alpha: 1)
        let baseAttributes: [NSAttributedString.Key: Any] = [
            .font: baseFont,
            .foregroundColor: textColor,
            .paragraphStyle: baseParagraph
        ]

        let undoWasEnabled = textView.undoManager?.isUndoRegistrationEnabled ?? false
        if undoWasEnabled { textView.undoManager?.disableUndoRegistration() }
        storage.beginEditing()
        storage.setAttributes(baseAttributes, range: fullRange)

        var decorations: [MarkdownBlockDecoration] = []
        for span in snapshot.spans {
            guard isValid(span.range, in: storage) else { continue }
            switch span.kind {
            case let .heading(level):
                let scale: CGFloat
                switch level {
                case 1: scale = 2.0
                case 2: scale = 1.58
                case 3: scale = 1.32
                case 4: scale = 1.14
                default: scale = 1.0
                }
                let headingFont = typeface.font(size: fontSize * scale)
                let resolvedFont = NSFontManager.shared.convert(headingFont, toHaveTrait: .boldFontMask)
                let paragraph = paragraphStyle(fontSize: fontSize * scale, lineHeight: 1.18)
                paragraph.paragraphSpacingBefore = fontSize * (level == 1 ? 1.25 : 0.9)
                paragraph.paragraphSpacing = fontSize * 0.58
                storage.addAttributes([
                    .font: resolvedFont,
                    .paragraphStyle: paragraph,
                    .foregroundColor: textColor
                ], range: span.range)

            case .strong:
                convertFont(in: span.range, storage: storage, trait: .boldFontMask)

            case .emphasis:
                convertFont(in: span.range, storage: storage, trait: .italicFontMask)

            case .strikethrough:
                storage.addAttribute(
                    .strikethroughStyle,
                    value: NSUnderlineStyle.single.rawValue,
                    range: span.range
                )

            case .inlineCode:
                storage.addAttributes([
                    .font: NSFont.monospacedSystemFont(ofSize: fontSize * 0.9, weight: .regular),
                    .foregroundColor: codeColor,
                    .backgroundColor: softBackground
                ], range: span.range)

            case .codeBlock:
                let paragraph = paragraphStyle(fontSize: fontSize * 0.9, lineHeight: 1.42)
                paragraph.headIndent = 15
                paragraph.firstLineHeadIndent = 15
                paragraph.tailIndent = -15
                paragraph.paragraphSpacingBefore = 8
                paragraph.paragraphSpacing = 8
                storage.addAttributes([
                    .font: NSFont.monospacedSystemFont(ofSize: fontSize * 0.9, weight: .regular),
                    .foregroundColor: codeColor,
                    .paragraphStyle: paragraph
                ], range: span.range)
                decorations.append(MarkdownBlockDecoration(kind: .code, range: span.range))

            case .blockQuote:
                let paragraph = paragraphStyle(fontSize: fontSize, lineHeight: lineHeight)
                paragraph.headIndent = 18
                paragraph.firstLineHeadIndent = 18
                paragraph.tailIndent = -8
                storage.addAttributes([
                    .foregroundColor: NSColor.secondaryLabelColor,
                    .paragraphStyle: paragraph
                ], range: span.range)
                decorations.append(MarkdownBlockDecoration(kind: .quote, range: span.range))

            case let .link(destination):
                let visibleRanges = subtract(span.markerRanges, from: span.range)
                for range in visibleRanges {
                    var attributes: [NSAttributedString.Key: Any] = [
                        .foregroundColor: accent,
                        .underlineStyle: NSUnderlineStyle.single.rawValue
                    ]
                    if let destination, let url = resolvedURL(destination, baseURL: baseURL) {
                        attributes[.link] = url
                    }
                    storage.addAttributes(attributes, range: range)
                }

            case .listItem:
                break

            case .thematicBreak:
                if !isActive(span.range, selection: selection) {
                    hide(span.range, in: storage)
                    decorations.append(MarkdownBlockDecoration(kind: .rule, range: span.range))
                }

            case .table:
                if isActive(span.range, selection: selection) {
                    let paragraph = paragraphStyle(fontSize: fontSize * 0.9, lineHeight: 1.38)
                    storage.addAttributes([
                        .font: NSFont.monospacedSystemFont(ofSize: fontSize * 0.9, weight: .regular),
                        .backgroundColor: softBackground,
                        .paragraphStyle: paragraph
                    ], range: span.range)
                    decorations.append(MarkdownBlockDecoration(kind: .tableSource, range: span.range))
                }

            case .mathBlock:
                storage.addAttributes([
                    .font: NSFont(name: "New York", size: fontSize * 1.04) ?? baseFont,
                    .backgroundColor: softBackground
                ], range: span.range)
                decorations.append(MarkdownBlockDecoration(kind: .math, range: span.range))

            case .frontMatter:
                storage.addAttributes([
                    .font: NSFont.monospacedSystemFont(ofSize: fontSize * 0.86, weight: .regular),
                    .foregroundColor: NSColor.secondaryLabelColor
                ], range: span.range)
                decorations.append(MarkdownBlockDecoration(kind: .frontMatter, range: span.range))
            }

            let active = isActive(span.range, selection: selection)
            for markerRange in span.markerRanges where isValid(markerRange, in: storage) {
                if active {
                    storage.addAttributes([
                        .font: baseFont,
                        .foregroundColor: markerColor,
                        .backgroundColor: NSColor.clear
                    ], range: markerRange)
                } else {
                    hide(markerRange, in: storage)
                }
            }
        }

        for task in snapshot.tasks where isValid(task.markerRange, in: storage) {
            if isActive(task.markerRange, selection: selection) {
                storage.addAttributes([
                    .font: baseFont,
                    .foregroundColor: markerColor,
                    .backgroundColor: NSColor.clear
                ], range: task.markerRange)
            } else if let attachment = checkboxAttachment(
                checked: task.isChecked,
                fontSize: fontSize,
                accent: accent
            ) {
                hide(task.markerRange, in: storage)
                storage.addAttribute(
                    .attachment,
                    value: attachment,
                    range: NSRange(location: task.markerRange.location, length: 1)
                )
            }
        }

        let availableWidth = max(280, textView.bounds.width - textView.textContainerInset.width * 2 - 12)
        for image in snapshot.images where isValid(image.range, in: storage) {
            guard !isActive(image.range, selection: selection),
                  let attachment = imageAttachment(
                    source: image.source,
                    baseURL: baseURL,
                    availableWidth: availableWidth,
                    fontSize: fontSize
                  ) else { continue }
            hide(image.range, in: storage)
            storage.addAttribute(
                .attachment,
                value: attachment,
                range: NSRange(location: image.range.location, length: 1)
            )
        }

        for table in snapshot.tables where isValid(table.range, in: storage) {
            guard !isActive(table.range, selection: selection),
                  let attachment = tableAttachment(
                    table.rows,
                    availableWidth: availableWidth,
                    fontSize: fontSize,
                    isDark: isDark
                  ) else { continue }
            hide(table.range, in: storage)
            storage.addAttribute(
                .attachment,
                value: attachment,
                range: NSRange(location: table.range.location, length: 1)
            )
        }

        storage.endEditing()
        if undoWasEnabled { textView.undoManager?.enableUndoRegistration() }

        textView.typingAttributes = baseAttributes
        textView.presentationDecorations = decorations
        textView.presentationTasks = snapshot.tasks
        textView.needsDisplay = true
        textView.layoutManager?.invalidateLayout(forCharacterRange: fullRange, actualCharacterRange: nil)
    }

    private static func paragraphStyle(fontSize: CGFloat, lineHeight: CGFloat) -> NSMutableParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = lineHeight
        paragraph.paragraphSpacing = fontSize * 0.3
        return paragraph
    }

    private static func convertFont(
        in range: NSRange,
        storage: NSTextStorage,
        trait: NSFontTraitMask
    ) {
        var replacements: [(NSRange, NSFont)] = []
        storage.enumerateAttribute(.font, in: range) { value, effectiveRange, _ in
            guard let font = value as? NSFont else { return }
            replacements.append((effectiveRange, NSFontManager.shared.convert(font, toHaveTrait: trait)))
        }
        for (effectiveRange, font) in replacements {
            storage.addAttribute(.font, value: font, range: effectiveRange)
        }
    }

    private static func hide(_ range: NSRange, in storage: NSTextStorage) {
        guard isValid(range, in: storage) else { return }
        storage.addAttributes([
            .font: NSFont.systemFont(ofSize: 0.1),
            .foregroundColor: NSColor.clear,
            .backgroundColor: NSColor.clear,
            .underlineStyle: 0,
            .strikethroughStyle: 0,
            .kern: -0.1
        ], range: range)
    }

    private static func isActive(_ range: NSRange, selection: NSRange) -> Bool {
        if selection.length == 0 {
            return selection.location >= range.location && selection.location <= NSMaxRange(range)
        }
        return NSIntersectionRange(range, selection).length > 0
    }

    private static func isValid(_ range: NSRange, in storage: NSTextStorage) -> Bool {
        range.location != NSNotFound && range.location >= 0 && range.length >= 0 && NSMaxRange(range) <= storage.length
    }

    private static func subtract(_ removed: [NSRange], from range: NSRange) -> [NSRange] {
        var result: [NSRange] = [range]
        for marker in removed {
            result = result.flatMap { candidate -> [NSRange] in
                let intersection = NSIntersectionRange(candidate, marker)
                guard intersection.length > 0 else { return [candidate] }
                var pieces: [NSRange] = []
                if intersection.location > candidate.location {
                    pieces.append(NSRange(
                        location: candidate.location,
                        length: intersection.location - candidate.location
                    ))
                }
                if NSMaxRange(intersection) < NSMaxRange(candidate) {
                    pieces.append(NSRange(
                        location: NSMaxRange(intersection),
                        length: NSMaxRange(candidate) - NSMaxRange(intersection)
                    ))
                }
                return pieces
            }
        }
        return result.filter { $0.length > 0 }
    }

    private static func resolvedURL(_ value: String, baseURL: URL?) -> URL? {
        if let absolute = URL(string: value), absolute.scheme != nil { return absolute }
        guard let baseURL else { return URL(string: value) }
        let decoded = value.removingPercentEncoding ?? value
        return baseURL.appendingPathComponent(decoded).standardizedFileURL
    }

    private static func checkboxAttachment(
        checked: Bool,
        fontSize: CGFloat,
        accent: NSColor
    ) -> NSTextAttachment? {
        let symbolName = checked ? "checkmark.square.fill" : "square"
        guard let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Task")?
            .withSymbolConfiguration(.init(pointSize: max(13, fontSize * 0.92), weight: .regular)) else { return nil }
        image.isTemplate = true
        let attachment = NSTextAttachment()
        attachment.image = image
        let side = max(14, fontSize)
        attachment.bounds = NSRect(x: 0, y: -2, width: side, height: side)
        attachment.attachmentCell = TintedAttachmentCell(image: image, tint: checked ? accent : .secondaryLabelColor)
        return attachment
    }

    private static func imageAttachment(
        source: String,
        baseURL: URL?,
        availableWidth: CGFloat,
        fontSize: CGFloat
    ) -> NSTextAttachment? {
        guard let url = resolvedURL(source, baseURL: baseURL), url.isFileURL,
              let image = NSImage(contentsOf: url), image.size.width > 0, image.size.height > 0 else { return nil }
        let maxWidth = min(availableWidth, 760)
        let width = min(image.size.width, maxWidth)
        let height = min(image.size.height * (width / image.size.width), 440)
        let attachment = NSTextAttachment()
        attachment.image = image
        attachment.bounds = NSRect(x: 0, y: -height + fontSize * 1.15, width: width, height: height)
        return attachment
    }

    private static func tableAttachment(
        _ rows: [[String]],
        availableWidth: CGFloat,
        fontSize: CGFloat,
        isDark: Bool
    ) -> NSTextAttachment? {
        let columnCount = rows.map(\.count).max() ?? 0
        guard !rows.isEmpty, columnCount > 0 else { return nil }
        let width = min(max(320, availableWidth), 760)
        let rowHeight = max(30, fontSize * 1.9)
        let height = rowHeight * CGFloat(rows.count)
        let image = NSImage(size: NSSize(width: width, height: height), flipped: true) { rect in
            let background = isDark ? NSColor(calibratedWhite: 0.16, alpha: 1) : NSColor(calibratedWhite: 0.98, alpha: 1)
            let header = isDark ? NSColor(calibratedWhite: 0.22, alpha: 1) : NSColor(calibratedWhite: 0.94, alpha: 1)
            let line = isDark ? NSColor.white.withAlphaComponent(0.13) : NSColor.black.withAlphaComponent(0.12)
            background.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7).fill()
            header.setFill()
            NSBezierPath(rect: NSRect(x: 0, y: 0, width: width, height: rowHeight)).fill()

            let cellWidth = width / CGFloat(columnCount)
            line.setStroke()
            let grid = NSBezierPath()
            grid.lineWidth = 1
            for column in 1..<columnCount {
                let x = CGFloat(column) * cellWidth
                grid.move(to: NSPoint(x: x, y: 0))
                grid.line(to: NSPoint(x: x, y: height))
            }
            for row in 1..<rows.count {
                let y = CGFloat(row) * rowHeight
                grid.move(to: NSPoint(x: 0, y: y))
                grid.line(to: NSPoint(x: width, y: y))
            }
            grid.stroke()

            for (rowIndex, row) in rows.enumerated() {
                for columnIndex in 0..<columnCount {
                    let text = row.indices.contains(columnIndex) ? row[columnIndex] : ""
                    let font = NSFont.systemFont(
                        ofSize: fontSize * 0.88,
                        weight: rowIndex == 0 ? .semibold : .regular
                    )
                    let paragraph = NSMutableParagraphStyle()
                    paragraph.lineBreakMode = .byTruncatingTail
                    let attributes: [NSAttributedString.Key: Any] = [
                        .font: font,
                        .foregroundColor: NSColor.labelColor,
                        .paragraphStyle: paragraph
                    ]
                    let cellRect = NSRect(
                        x: CGFloat(columnIndex) * cellWidth + 10,
                        y: CGFloat(rowIndex) * rowHeight + 6,
                        width: cellWidth - 20,
                        height: rowHeight - 10
                    )
                    (text as NSString).draw(in: cellRect, withAttributes: attributes)
                }
            }
            return true
        }
        let attachment = NSTextAttachment()
        attachment.image = image
        attachment.bounds = NSRect(x: 0, y: -height + fontSize * 1.15, width: width, height: height)
        return attachment
    }
}

private final class TintedAttachmentCell: NSTextAttachmentCell {
    private let tint: NSColor

    init(image: NSImage, tint: NSColor) {
        self.tint = tint
        super.init(imageCell: image)
    }

    required init(coder: NSCoder) {
        tint = .secondaryLabelColor
        super.init(coder: coder)
    }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        tint.set()
        super.draw(withFrame: cellFrame, in: controlView)
    }
}
