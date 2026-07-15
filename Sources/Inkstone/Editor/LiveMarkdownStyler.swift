import AppKit

struct MarkdownRenderedBlock {
    let image: NSImage
    let size: NSSize
}

struct MarkdownBlockDecoration {
    enum Kind {
        case heading(Int)
        case inlineCode
        case code
        case quote
        case rule
        case tableSource
        case math
        case frontMatter
        case bullet
        case task(Bool)
        case renderedBlock(MarkdownRenderedBlock)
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
        let palette = Palette(isDark: isDark)
        let baseFont = typeface.font(size: fontSize)
        let baseParagraph = paragraphStyle(fontSize: fontSize, lineHeight: max(1.58, lineHeight))
        let textColor = palette.text
        let markerColor = NSColor.secondaryLabelColor
        let accent = NSColor.controlAccentColor
        let softBackground = palette.soft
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
        textView.backgroundColor = palette.background
        textView.enclosingScrollView?.backgroundColor = palette.background

        let protectedBlankLineRanges = snapshot.spans.compactMap { span -> NSRange? in
            switch span.kind {
            case .codeBlock, .mathBlock: span.range
            default: nil
            }
        }
        collapseBlankLines(
            in: storage,
            source: snapshot.source,
            excluding: protectedBlankLineRanges,
            selection: selection
        )

        var decorations: [MarkdownBlockDecoration] = []
        for span in snapshot.spans {
            guard isValid(span.range, in: storage) else { continue }
            switch span.kind {
            case let .heading(level):
                let scale: CGFloat
                switch level {
                case 1: scale = 2.38
                case 2: scale = 1.70
                case 3: scale = 1.32
                case 4: scale = 1.10
                default: scale = 1.0
                }
                let headingFont = typeface.font(size: fontSize * scale)
                let resolvedFont = NSFontManager.shared.convert(headingFont, toHaveTrait: .boldFontMask)
                let paragraph = paragraphStyle(fontSize: fontSize * scale, lineHeight: 1.22)
                paragraph.paragraphSpacingBefore = fontSize * (level == 1 ? 1.7 : level == 2 ? 1.9 : 1.45)
                paragraph.paragraphSpacing = fontSize * (level <= 2 ? 0.88 : 0.66)
                storage.addAttributes([
                    .font: resolvedFont,
                    .paragraphStyle: paragraph,
                    .foregroundColor: textColor,
                    .kern: -fontSize * scale * 0.018
                ], range: span.range)
                if level <= 2 {
                    decorations.append(MarkdownBlockDecoration(kind: .heading(level), range: span.range))
                }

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

            case .highlight:
                storage.addAttributes([
                    .backgroundColor: palette.highlight,
                    .foregroundColor: textColor
                ], range: span.range)

            case .inlineCode:
                storage.addAttributes([
                    .font: NSFont.monospacedSystemFont(ofSize: fontSize * 0.9, weight: .regular),
                    .foregroundColor: codeColor,
                    .backgroundColor: softBackground
                ], range: span.range)
                decorations.append(MarkdownBlockDecoration(kind: .inlineCode, range: span.range))

            case .codeBlock:
                let paragraph = paragraphStyle(fontSize: fontSize * 0.9, lineHeight: 1.42)
                paragraph.headIndent = 15
                paragraph.firstLineHeadIndent = 15
                paragraph.tailIndent = -15
                paragraph.paragraphSpacingBefore = fontSize * 0.82
                paragraph.paragraphSpacing = fontSize * 0.92
                storage.addAttributes([
                    .font: NSFont.monospacedSystemFont(ofSize: fontSize * 0.9, weight: .regular),
                    .foregroundColor: codeColor,
                    .paragraphStyle: paragraph
                ], range: span.range)
                decorations.append(MarkdownBlockDecoration(kind: .code, range: span.range))

            case .blockQuote:
                let paragraph = paragraphStyle(fontSize: fontSize, lineHeight: lineHeight)
                paragraph.headIndent = 22
                paragraph.firstLineHeadIndent = 22
                paragraph.tailIndent = -14
                paragraph.paragraphSpacingBefore = fontSize * 0.62
                paragraph.paragraphSpacing = fontSize * 0.72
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
                if let decoration = styleListItem(
                    span,
                    in: storage,
                    selection: selection,
                    fontSize: fontSize,
                    baseFont: baseFont,
                    markerColor: markerColor
                ) {
                    decorations.append(decoration)
                }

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
                let paragraph = paragraphStyle(fontSize: fontSize * 1.04, lineHeight: 1.7)
                paragraph.alignment = .center
                paragraph.paragraphSpacingBefore = fontSize
                paragraph.paragraphSpacing = fontSize
                storage.addAttributes([
                    .font: NSFont(name: "New York", size: fontSize * 1.04) ?? baseFont,
                    .foregroundColor: textColor,
                    .paragraphStyle: paragraph
                ], range: span.range)
                decorations.append(MarkdownBlockDecoration(kind: .math, range: span.range))

            case .frontMatter:
                if isActive(span.range, selection: selection) {
                    let paragraph = paragraphStyle(fontSize: fontSize * 0.86, lineHeight: 1.5)
                    paragraph.headIndent = 14
                    paragraph.firstLineHeadIndent = 14
                    paragraph.tailIndent = -14
                    storage.addAttributes([
                        .font: NSFont.monospacedSystemFont(ofSize: fontSize * 0.86, weight: .regular),
                        .foregroundColor: NSColor.secondaryLabelColor,
                        .paragraphStyle: paragraph
                    ], range: span.range)
                    decorations.append(MarkdownBlockDecoration(kind: .frontMatter, range: span.range))
                }
            }

            let active = isActive(span.range, selection: selection)
            if span.kind == .listItem { continue }
            let compactMarkerLines: Bool
            switch span.kind {
            case .codeBlock, .mathBlock: compactMarkerLines = true
            default: compactMarkerLines = false
            }
            for markerRange in span.markerRanges where isValid(markerRange, in: storage) {
                if active {
                    storage.addAttributes([
                        .font: baseFont,
                        .foregroundColor: markerColor,
                        .backgroundColor: NSColor.clear
                    ], range: markerRange)
                } else {
                    hide(markerRange, in: storage, compactParagraphs: compactMarkerLines)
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
            } else {
                hide(task.markerRange, in: storage)
                reserveInlineMarker(
                    task.markerRange,
                    in: storage,
                    fontSize: fontSize,
                    width: fontSize * 1.65
                )
                decorations.append(MarkdownBlockDecoration(
                    kind: .task(task.isChecked),
                    range: task.markerRange
                ))
            }
        }

        let availableWidth = max(280, textView.bounds.width - textView.textContainerInset.width * 2 - 12)
        for image in snapshot.images where isValid(image.range, in: storage) {
            guard !isActive(image.range, selection: selection) else { continue }
            let block = imageBlock(
                    source: image.source,
                    altText: image.altText,
                    baseURL: baseURL,
                    availableWidth: availableWidth,
                    fontSize: fontSize,
                    palette: palette
                  )
            reserveRenderedBlock(block, in: image.range, storage: storage, fontSize: fontSize)
            decorations.append(MarkdownBlockDecoration(kind: .renderedBlock(block), range: image.range))
        }

        for table in snapshot.tables where isValid(table.range, in: storage) {
            guard !isActive(table.range, selection: selection),
                  let block = tableBlock(
                    table.rows,
                    availableWidth: availableWidth,
                    fontSize: fontSize,
                    palette: palette
                  ) else { continue }
            reserveRenderedBlock(block, in: table.range, storage: storage, fontSize: fontSize)
            decorations.append(MarkdownBlockDecoration(kind: .renderedBlock(block), range: table.range))
        }

        for span in snapshot.spans where span.kind == .frontMatter && isValid(span.range, in: storage) {
            guard !isActive(span.range, selection: selection) else { continue }
            let block = frontMatterBlock(
                    source: snapshot.source,
                    range: span.range,
                    availableWidth: availableWidth,
                    fontSize: fontSize,
                    palette: palette
                )
            reserveRenderedBlock(block, in: span.range, storage: storage, fontSize: fontSize)
            decorations.append(MarkdownBlockDecoration(kind: .renderedBlock(block), range: span.range))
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
        paragraph.paragraphSpacing = fontSize * 0.78
        return paragraph
    }

    private static func collapseBlankLines(
        in storage: NSTextStorage,
        source: String,
        excluding excludedRanges: [NSRange],
        selection: NSRange
    ) {
        guard let regex = try? NSRegularExpression(
            pattern: #"(?m)^[\t ]*(?:\r\n|\r|\n)"#
        ) else { return }
        let fullRange = NSRange(location: 0, length: (source as NSString).length)
        for match in regex.matches(in: source, range: fullRange) {
            guard !isActive(match.range, selection: selection),
                  !excludedRanges.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) else {
                continue
            }
            hide(match.range, in: storage, compactParagraphs: true)
        }
    }

    private static func styleListItem(
        _ span: MarkdownPresentationSpan,
        in storage: NSTextStorage,
        selection: NSRange,
        fontSize: CGFloat,
        baseFont: NSFont,
        markerColor: NSColor
    ) -> MarkdownBlockDecoration? {
        guard let markerRange = span.markerRanges.first,
              isValid(markerRange, in: storage) else { return nil }
        let source = storage.string as NSString
        let marker = source.substring(with: markerRange)
        let lineRange = source.lineRange(for: NSRange(location: markerRange.location, length: 0))
        let indentation = marker.prefix { $0 == " " || $0 == "\t" }
            .reduce(CGFloat.zero) { value, character in value + (character == "\t" ? 4 : 1) }
        let depth = max(0, floor(indentation / 2))
        let leading = depth * fontSize * 1.2
        let paragraph = paragraphStyle(fontSize: fontSize, lineHeight: 1.58)
        paragraph.firstLineHeadIndent = leading
        paragraph.headIndent = leading + fontSize * 1.55
        paragraph.tailIndent = -8
        paragraph.paragraphSpacing = fontSize * 0.34
        storage.addAttribute(.paragraphStyle, value: paragraph, range: lineRange)

        let lineIsActive = isActive(lineRange, selection: selection)
        if lineIsActive {
            storage.addAttributes([
                .font: baseFont,
                .foregroundColor: markerColor,
                .backgroundColor: NSColor.clear
            ], range: markerRange)
            return nil
        }

        let trimmed = marker.trimmingCharacters(in: .whitespaces)
        guard trimmed == "-" || trimmed == "+" || trimmed == "*" else {
            storage.addAttributes([
                .foregroundColor: markerColor,
                .font: NSFont.monospacedDigitSystemFont(ofSize: fontSize * 0.92, weight: .medium)
            ], range: markerRange)
            return nil
        }

        hide(markerRange, in: storage)
        reserveInlineMarker(
            markerRange,
            in: storage,
            fontSize: fontSize,
            width: fontSize * 1.05
        )
        return MarkdownBlockDecoration(kind: .bullet, range: markerRange)
    }

    private static func reserveInlineMarker(
        _ range: NSRange,
        in storage: NSTextStorage,
        fontSize: CGFloat,
        width: CGFloat
    ) {
        guard range.length > 0, isValid(range, in: storage) else { return }
        storage.addAttributes([
            .font: NSFont.systemFont(ofSize: fontSize),
            .foregroundColor: NSColor.clear,
            .backgroundColor: NSColor.clear,
            .kern: width * 0.58
        ], range: NSRange(location: range.location, length: 1))
    }

    private static func reserveRenderedBlock(
        _ block: MarkdownRenderedBlock,
        in range: NSRange,
        storage: NSTextStorage,
        fontSize: CGFloat
    ) {
        hide(range, in: storage, compactParagraphs: true)
        let paragraph = NSMutableParagraphStyle()
        let reservedHeight = block.size.height + fontSize * 1.45
        paragraph.minimumLineHeight = reservedHeight
        paragraph.maximumLineHeight = reservedHeight
        paragraph.paragraphSpacing = fontSize * 0.42
        storage.addAttributes([
            .font: NSFont.systemFont(ofSize: 0.1),
            .foregroundColor: NSColor.clear,
            .backgroundColor: NSColor.clear,
            .paragraphStyle: paragraph,
            .kern: -0.1
        ], range: NSRange(location: range.location, length: 1))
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

    private static func hide(
        _ range: NSRange,
        in storage: NSTextStorage,
        compactParagraphs: Bool = false
    ) {
        guard isValid(range, in: storage) else { return }
        var attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 0.1),
            .foregroundColor: NSColor.clear,
            .backgroundColor: NSColor.clear,
            .underlineStyle: 0,
            .strikethroughStyle: 0,
            .kern: -0.1
        ]
        if compactParagraphs {
            let paragraph = NSMutableParagraphStyle()
            paragraph.minimumLineHeight = 0.1
            paragraph.maximumLineHeight = 0.1
            paragraph.lineSpacing = 0
            paragraph.paragraphSpacing = 0
            paragraph.paragraphSpacingBefore = 0
            attributes[.paragraphStyle] = paragraph
        }
        storage.addAttributes(attributes, range: range)
    }

    private static func isActive(_ range: NSRange, selection: NSRange) -> Bool {
        if selection.length == 0 {
            if range.length == 0 { return selection.location == range.location }
            return selection.location >= range.location && selection.location < NSMaxRange(range)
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

    private static func imageBlock(
        source: String,
        altText: String,
        baseURL: URL?,
        availableWidth: CGFloat,
        fontSize: CGFloat,
        palette: Palette
    ) -> MarkdownRenderedBlock {
        guard let image = loadImage(source: source, baseURL: baseURL),
              image.size.width > 0, image.size.height > 0 else {
            return missingImageBlock(
                altText: altText,
                availableWidth: availableWidth,
                fontSize: fontSize,
                palette: palette
            )
        }
        let maxWidth = min(availableWidth, 760)
        let width = min(image.size.width, maxWidth)
        let height = min(image.size.height * (width / image.size.width), 440)
        return MarkdownRenderedBlock(image: image, size: NSSize(width: width, height: height))
    }

    private static func loadImage(source: String, baseURL: URL?) -> NSImage? {
        if source.hasPrefix("data:"),
           let comma = source.firstIndex(of: ",") {
            let metadata = String(source[source.startIndex..<comma])
            let payload = String(source[source.index(after: comma)...])
            let data: Data?
            if metadata.contains(";base64") {
                data = Data(base64Encoded: payload)
            } else if let decoded = payload.removingPercentEncoding {
                data = decoded.data(using: .utf8)
            } else {
                data = nil
            }
            return data.flatMap(NSImage.init(data:))
        }

        guard let url = resolvedURL(source, baseURL: baseURL), url.isFileURL else { return nil }
        return NSImage(contentsOf: url)
    }

    private static func missingImageBlock(
        altText: String,
        availableWidth: CGFloat,
        fontSize: CGFloat,
        palette: Palette
    ) -> MarkdownRenderedBlock {
        let width = min(max(260, availableWidth), 760)
        let height = max(64, fontSize * 4)
        let image = NSImage(size: NSSize(width: width, height: height), flipped: true) { rect in
            palette.soft.setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8).fill()
            palette.line.setStroke()
            let border = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
            border.lineWidth = 1
            border.stroke()
            let title = altText.isEmpty ? "Image unavailable" : altText
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: fontSize * 0.9, weight: .medium),
                .foregroundColor: palette.muted
            ]
            let size = (title as NSString).size(withAttributes: attributes)
            (title as NSString).draw(
                at: NSPoint(x: 18, y: max(8, (height - size.height) * 0.5)),
                withAttributes: attributes
            )
            return true
        }
        return MarkdownRenderedBlock(image: image, size: NSSize(width: width, height: height))
    }

    private static func tableBlock(
        _ rows: [[String]],
        availableWidth: CGFloat,
        fontSize: CGFloat,
        palette: Palette
    ) -> MarkdownRenderedBlock? {
        let columnCount = rows.map(\.count).max() ?? 0
        guard !rows.isEmpty, columnCount > 0 else { return nil }
        let width = min(max(320, availableWidth), 760)
        let cellWidth = width / CGFloat(columnCount)
        let cellPadding: CGFloat = 11
        let rowHeights = rows.enumerated().map { rowIndex, row -> CGFloat in
            let font = NSFont.systemFont(
                ofSize: fontSize * 0.92,
                weight: rowIndex == 0 ? .semibold : .regular
            )
            let maximumTextHeight = (0..<columnCount).map { columnIndex -> CGFloat in
                let text = row.indices.contains(columnIndex) ? row[columnIndex] : ""
                return ceil((text as NSString).boundingRect(
                    with: NSSize(width: max(30, cellWidth - cellPadding * 2), height: 500),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: [.font: font]
                ).height)
            }.max() ?? fontSize
            return max(fontSize * 2.25, maximumTextHeight + cellPadding * 1.35)
        }
        let height = rowHeights.reduce(0, +)
        let image = NSImage(size: NSSize(width: width, height: height), flipped: true) { rect in
            palette.background.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7).fill()
            palette.soft.setFill()
            NSBezierPath(rect: NSRect(x: 0, y: 0, width: width, height: rowHeights[0])).fill()

            palette.line.setStroke()
            let grid = NSBezierPath()
            grid.lineWidth = 1
            for column in 1..<columnCount {
                let x = CGFloat(column) * cellWidth
                grid.move(to: NSPoint(x: x, y: 0))
                grid.line(to: NSPoint(x: x, y: height))
            }
            var separatorY = rowHeights[0]
            for row in 1..<rows.count {
                let y = separatorY
                grid.move(to: NSPoint(x: 0, y: y))
                grid.line(to: NSPoint(x: width, y: y))
                separatorY += rowHeights[row]
            }
            grid.stroke()

            var rowY: CGFloat = 0
            for (rowIndex, row) in rows.enumerated() {
                for columnIndex in 0..<columnCount {
                    let text = row.indices.contains(columnIndex) ? row[columnIndex] : ""
                    let font = NSFont.systemFont(
                        ofSize: fontSize * 0.88,
                        weight: rowIndex == 0 ? .semibold : .regular
                    )
                    let paragraph = NSMutableParagraphStyle()
                    paragraph.lineBreakMode = .byWordWrapping
                    let attributes: [NSAttributedString.Key: Any] = [
                        .font: font,
                        .foregroundColor: palette.text,
                        .paragraphStyle: paragraph
                    ]
                    let cellRect = NSRect(
                        x: CGFloat(columnIndex) * cellWidth + cellPadding,
                        y: rowY + cellPadding * 0.62,
                        width: cellWidth - cellPadding * 2,
                        height: rowHeights[rowIndex] - cellPadding
                    )
                    (text as NSString).draw(in: cellRect, withAttributes: attributes)
                }
                rowY += rowHeights[rowIndex]
            }

            palette.line.setStroke()
            let border = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 7, yRadius: 7)
            border.lineWidth = 1
            border.stroke()
            return true
        }
        return MarkdownRenderedBlock(image: image, size: NSSize(width: width, height: height))
    }

    private static func frontMatterBlock(
        source: String,
        range: NSRange,
        availableWidth: CGFloat,
        fontSize: CGFloat,
        palette: Palette
    ) -> MarkdownRenderedBlock {
        let value = (source as NSString).substring(with: range)
        let metadataCount = value.components(separatedBy: .newlines)
            .filter { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                return !trimmed.isEmpty && trimmed != "---"
            }.count
        let label = metadataCount == 1 ? "Document metadata · 1 field" : "Document metadata · \(metadataCount) fields"
        let width = min(max(260, availableWidth), 760)
        let height = max(42, fontSize * 2.7)
        let image = NSImage(size: NSSize(width: width, height: height), flipped: true) { rect in
            palette.soft.setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8).fill()
            palette.line.setStroke()
            let border = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
            border.lineWidth = 1
            border.stroke()
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: fontSize * 0.84, weight: .semibold),
                .foregroundColor: palette.muted
            ]
            let textSize = (label as NSString).size(withAttributes: attributes)
            (label as NSString).draw(
                at: NSPoint(x: 14, y: max(7, (height - textSize.height) * 0.5)),
                withAttributes: attributes
            )
            return true
        }
        return MarkdownRenderedBlock(image: image, size: NSSize(width: width, height: height))
    }
}

private struct Palette {
    let background: NSColor
    let text: NSColor
    let muted: NSColor
    let line: NSColor
    let soft: NSColor
    let quote: NSColor
    let highlight: NSColor

    init(isDark: Bool) {
        if isDark {
            background = NSColor(calibratedRed: 0.114, green: 0.114, blue: 0.11, alpha: 1)
            text = NSColor(calibratedRed: 0.914, green: 0.91, blue: 0.894, alpha: 1)
            muted = NSColor(calibratedRed: 0.604, green: 0.60, blue: 0.576, alpha: 1)
            line = NSColor(calibratedRed: 0.224, green: 0.224, blue: 0.212, alpha: 1)
            soft = NSColor(calibratedRed: 0.153, green: 0.153, blue: 0.145, alpha: 1)
            quote = NSColor(calibratedRed: 0.157, green: 0.145, blue: 0.133, alpha: 1)
            highlight = NSColor(calibratedRed: 0.76, green: 0.56, blue: 0.18, alpha: 0.38)
        } else {
            background = NSColor(calibratedRed: 0.984, green: 0.984, blue: 0.98, alpha: 1)
            text = NSColor(calibratedRed: 0.157, green: 0.157, blue: 0.149, alpha: 1)
            muted = NSColor(calibratedRed: 0.475, green: 0.475, blue: 0.455, alpha: 1)
            line = NSColor(calibratedRed: 0.906, green: 0.902, blue: 0.886, alpha: 1)
            soft = NSColor(calibratedRed: 0.953, green: 0.949, blue: 0.937, alpha: 1)
            quote = NSColor(calibratedRed: 0.969, green: 0.949, blue: 0.925, alpha: 1)
            highlight = NSColor(calibratedRed: 0.95, green: 0.82, blue: 0.47, alpha: 0.55)
        }
    }
}
